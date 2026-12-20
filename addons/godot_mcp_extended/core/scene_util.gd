@tool
class_name MCPSceneUtil
extends RefCounted
## Helpers for tool suites that edit the scene open in the editor. Static
## functions only. Results are {"ok": true, ...} or an error envelope that is
## also a valid tool answer (ok = false, success = false, code, error).


static func fail(code: String, msg: String) -> Dictionary:
        return {"ok": false, "success": false, "code": code, "error": msg}


## Root of the scene being edited (null outside the editor or with no scene).
static func edited_root() -> Node:
        if not Engine.is_editor_hint():
                return null
        return EditorInterface.get_edited_scene_root()


## The edited scene root; NO_SCENE when there is none.
static func scene() -> Dictionary:
        var root := edited_root()
        if root == null:
                return fail("NO_SCENE", "no scene is open in the editor")
        return {"ok": true, "root": root}


## Node at `path` relative to the edited scene root; "." is the root itself.
static func find(path: String) -> Dictionary:
        var s := scene()
        if not s["ok"]:
                return s
        var root: Node = s["root"]
        var p := path.strip_edges()
        if p.is_empty():
                p = "."
        var node: Node = root if p == "." else root.get_node_or_null(NodePath(p))
        if node == null:
                return fail("NODE_NOT_FOUND", "no node at \"%s\" in the open scene" % p)
        return {"ok": true, "root": root, "node": node}


## Like find(), but the node must be an instance of `klass`.
static func find_typed(path: String, klass: String, label: String) -> Dictionary:
        var f := find(path)
        if not f["ok"]:
                return f
        var node: Node = f["node"]
        if not node.is_class(klass):
                var shown := path if not path.strip_edges().is_empty() else "."
                return fail("INVALID_PARAMS", "\"%s\" is a %s, not a %s" % [shown, node.get_class(), label])
        return f


## Path of a node relative to the edited scene root.
static func relative(node: Node) -> String:
        var root := edited_root()
        if root == null or node == root:
                return "." if node == root else String(node.get_path())
        var p := String(root.get_path_to(node))
        return p if not p.is_empty() else "."


static func mark_unsaved() -> void:
        if Engine.is_editor_hint():
                EditorInterface.mark_scene_as_unsaved()


## Calls a lambda Callable on behalf of an UndoRedo action (see undoable()).
## The editor UndoRedo only accepts (Object, "method", args...) since the
## Callable overload was removed; lambdas ride through this bridge node,
## which stays alive under the editor root so a late Ctrl+Z/R still finds it.
class MCPUndoBridge extends Node:
        var do_cb: Callable = Callable()
        var undo_cb: Callable = Callable()

        func run_do() -> void:
                do_cb.call()

        func run_undo() -> void:
                undo_cb.call()


## Run a scene-tree mutation as an undoable editor action so it shows up in
## the editor's own Ctrl+Z history. `do_cb` performs the change and
## `undo_cb` reverses it; both usually capture the affected nodes. When the
## server has no undo manager (headless/test runs) the change just executes.
static func undoable(server: Node, action_name: String, context: Node, do_cb: Callable, undo_cb: Callable) -> void:
        var ur: EditorUndoRedoManager = null
        if server != null and is_instance_valid(server):
                ur = server.get_undo_redo()
        if ur == null:
                do_cb.call()
                return
        var bridge := MCPUndoBridge.new()
        bridge.do_cb = do_cb
        bridge.undo_cb = undo_cb
        context.get_tree().root.add_child.call_deferred(bridge)
        ur.create_action(action_name, UndoRedo.MergeMode.MERGE_DISABLE, context)
        ur.add_do_method(bridge, "run_do")
        ur.add_undo_method(bridge, "run_undo")
        ur.commit_action(true)
        mark_unsaved()


## `wanted` made unique among the children of `parent`.
static func unique_name(parent: Node, wanted: String, fallback: String) -> String:
        var name := wanted.strip_edges()
        for c in [".", "/", ":", "@", "%", "\"", "'"]:
                name = name.replace(c, "_")
        if name.is_empty():
                name = fallback
        if not parent.has_node(name):
                return name
        var i := 2
        while parent.has_node("%s%d" % [name, i]):
                i += 1
        return "%s%d" % [name, i]


static func set_owner_recursive(node: Node, owner: Node) -> void:
        node.owner = owner
        for child in node.get_children():
                set_owner_recursive(child, owner)


## Add `node` to `parent` under a unique name, owned by the scene root so it
## is saved with the scene.
static func attach(node: Node, parent: Node, root: Node, wanted_name: String, fallback: String) -> void:
        node.name = unique_name(parent, wanted_name, fallback)
        parent.add_child(node)
        set_owner_recursive(node, root)


## Resource at `res_path` that must be an instance of `klass`; "" or null
## answer null (the caller decides whether that is allowed).
static func load_typed(res_path, klass: String, label: String) -> Dictionary:
        if res_path == null or (typeof(res_path) == TYPE_STRING and String(res_path).strip_edges().is_empty()):
                return {"ok": true, "resource": null}
        if typeof(res_path) != TYPE_STRING:
                return fail("INVALID_PARAMS", "%s must be a resource path string" % label)
        var path := String(res_path).strip_edges()
        if not ResourceLoader.exists(path):
                return fail("NOT_FOUND", "%s not found: %s" % [label, path])
        var res = load(path)
        if not (res is Resource) or not (res as Resource).is_class(klass):
                return fail("INVALID_PARAMS", "not a %s: %s" % [klass, path])
        return {"ok": true, "resource": res}
