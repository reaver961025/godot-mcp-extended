// Package tasks implements the MCP Tasks primitive (2025-11-25 core +
// io.modelcontextprotocol/tasks extension framing): durable handles for
// long-running tool calls that clients poll instead of blocking.
//
// A task wraps one tools/call. The server creates the record BEFORE the
// response is sent, runs the handler in the background, and the client
// polls tasks/get until the status reaches a terminal state
// (completed / failed / cancelled). tasks/update delivers mid-flight input
// (elicitation answers) to a task waiting in input_required.
package tasks

import (
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"sync"
	"time"

	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
)

// Task is one durable execution record.
type Task struct {
	mu sync.Mutex

	id      string
	tool    string
	status  string
	message string

	createdAt time.Time
	finished  time.Time
	ttlMs     int
	pollMs    int

	// result is the final CallToolResult of a completed task.
	result *mcp.CallToolResult
	// err is the JSON-RPC error of a failed task.
	err *mcp.JSONRPCError

	// inputRequests are the pending server-to-client requests surfaced while
	// the task waits in input_required.
	inputRequests map[string]any
	// responses receives the client's answers delivered via tasks/update.
	responses chan map[string]any

	// cancel signals cooperative cancellation to the executor.
	cancelled bool
	cancelCh  chan struct{}

	// notifyFunc fires on every status transition (wired by the manager).
	notifyFunc func(snapshot mcp.TaskSnapshot)
}

// Manager owns the task records of this server process.
type Manager struct {
	mu     sync.Mutex
	tasks  map[string]*Task
	order  []string
	notify func(snapshot mcp.TaskSnapshot)
	stopGC chan struct{}
	gcOnce sync.Once
}

// NewManager creates the manager and starts a background TTL collector.
func NewManager() *Manager {
	m := &Manager{
		tasks:  map[string]*Task{},
		stopGC: make(chan struct{}),
	}
	go m.gcLoop()
	return m
}

// SetNotify wires an optional callback fired on every status transition
// (used to forward notifications/tasks to connected clients).
func (m *Manager) SetNotify(fn func(snapshot mcp.TaskSnapshot)) {
	m.mu.Lock()
	m.notify = fn
	m.mu.Unlock()
}

// Create registers a new task in working state.
func (m *Manager) Create(tool string) *Task {
	id := newTaskID()
	t := &Task{
		id:        id,
		tool:      tool,
		status:    mcp.TaskWorking,
		createdAt: time.Now(),
		ttlMs:     3600_000,
		pollMs:    500,
		responses: make(chan map[string]any, 4),
		cancelCh:  make(chan struct{}),
	}
	m.mu.Lock()
	m.tasks[id] = t
	m.order = append(m.order, id)
	if len(m.order) > 512 {
		oldest := m.order[0]
		delete(m.tasks, oldest)
		m.order = m.order[1:]
	}
	t.notifyFunc = m.notify
	m.mu.Unlock()
	if t.notifyFunc != nil {
		t.notifyFunc(t.Snapshot())
	}
	return t
}

// Get returns a task by id.
func (m *Manager) Get(id string) (*Task, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	t, ok := m.tasks[id]
	return t, ok
}

// List returns every task snapshot, oldest first.
func (m *Manager) List() []mcp.TaskSnapshot {
	m.mu.Lock()
	ids := append([]string(nil), m.order...)
	m.mu.Unlock()
	out := make([]mcp.TaskSnapshot, 0, len(ids))
	for _, id := range ids {
		if t, ok := m.Get(id); ok {
			out = append(out, t.Snapshot())
		}
	}
	return out
}

// Cancel marks a task cancelled. Cancellation is cooperative: the executor
// observes the signal and decides how to stop.
func (m *Manager) Cancel(id string) bool {
	t, ok := m.Get(id)
	if !ok {
		return false
	}
	return t.cancel()
}

// Update delivers inputResponses (answers to inputRequests) to a task that
// is waiting in input_required.
func (m *Manager) Update(id string, inputResponses map[string]any) error {
	t, ok := m.Get(id)
	if !ok {
		return fmt.Errorf("unknown task %s", id)
	}
	return t.deliverInput(inputResponses)
}

// Close stops the TTL collector.
func (m *Manager) Close() {
	m.gcOnce.Do(func() { close(m.stopGC) })
}

func (m *Manager) gcLoop() {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-m.stopGC:
			return
		case <-ticker.C:
			m.sweep()
		}
	}
}

func (m *Manager) sweep() {
	now := time.Now()
	m.mu.Lock()
	var expired []string
	kept := m.order[:0]
	for _, id := range m.order {
		t := m.tasks[id]
		t.mu.Lock()
		dead := t.status == mcp.TaskCompleted || t.status == mcp.TaskFailed || t.status == mcp.TaskCancelled
		if dead && now.Sub(t.finished) > time.Duration(t.ttlMs)*time.Millisecond {
			expired = append(expired, id)
		} else {
			kept = append(kept, id)
		}
		t.mu.Unlock()
	}
	for _, id := range expired {
		delete(m.tasks, id)
	}
	m.order = kept
	m.mu.Unlock()
}

// CancelContext lets the executor observe cancellation.
type CancelContext struct {
	Done <-chan struct{}
}

// Cancelled reports whether tasks/cancel was called.
func (c CancelContext) Cancelled() bool {
	select {
	case <-c.Done:
		return true
	default:
		return false
	}
}

// RunFunc executes the wrapped work.
type RunFunc func(ctx CancelContext) (*mcp.CallToolResult, error)

// Execute runs fn in the background and moves the task to its terminal
// state when it returns. It returns immediately.
func (t *Task) Execute(fn RunFunc) {
	go func() {
		res, err := fn(CancelContext{Done: t.cancelCh})
		if t.Cancelled() {
			t.finish(mcp.TaskCancelled, "cancelled", nil, nil)
			return
		}
		if err != nil {
			t.finish(mcp.TaskFailed, "", nil, &mcp.JSONRPCError{Code: -32000, Message: err.Error()})
			return
		}
		t.finish(mcp.TaskCompleted, "", res, nil)
	}()
}

// SetInputRequired moves the task to input_required and blocks until the
// client answers via tasks/update (or the task is cancelled). It returns
// the delivered responses.
func (t *Task) SetInputRequired(inputRequests map[string]any) map[string]any {
	t.mu.Lock()
	t.status = mcp.TaskInputNeeded
	t.inputRequests = inputRequests
	t.mu.Unlock()
	t.pushSnapshot()
	select {
	case res := <-t.responses:
		t.mu.Lock()
		t.status = mcp.TaskWorking
		t.inputRequests = nil
		t.mu.Unlock()
		t.pushSnapshot()
		return res
	case <-t.cancelCh:
		t.finish(mcp.TaskCancelled, "cancelled while waiting for input", nil, nil)
		return nil
	}
}

// SetMessage updates the human-readable progress message.
func (t *Task) SetMessage(msg string) {
	t.mu.Lock()
	t.message = msg
	t.mu.Unlock()
	t.pushSnapshot()
}

// Tool returns the tool this task wraps.
func (t *Task) Tool() string {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.tool
}

// Cancel marks the task cancelled cooperatively.
func (t *Task) cancel() bool {
	t.mu.Lock()
	terminal := t.status == mcp.TaskCompleted || t.status == mcp.TaskFailed || t.status == mcp.TaskCancelled
	if terminal {
		t.mu.Unlock()
		return false
	}
	if !t.cancelled {
		t.cancelled = true
		close(t.cancelCh)
	}
	t.mu.Unlock()
	t.finish(mcp.TaskCancelled, "cancelled", nil, nil)
	return true
}

// Cancelled reports whether the task was cancelled.
func (t *Task) Cancelled() bool {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.cancelled
}

// DeliverInput is the tasks/update path.
func (t *Task) deliverInput(inputResponses map[string]any) error {
	t.mu.Lock()
	status := t.status
	t.mu.Unlock()
	if status != mcp.TaskInputNeeded {
		return fmt.Errorf("task %s is not waiting for input (status %s)", t.id, status)
	}
	select {
	case t.responses <- inputResponses:
		return nil
	default:
		return fmt.Errorf("task %s already has pending input", t.id)
	}
}

func (t *Task) finish(status, message string, res *mcp.CallToolResult, err *mcp.JSONRPCError) {
	t.mu.Lock()
	if t.status == mcp.TaskCompleted || t.status == mcp.TaskFailed || t.status == mcp.TaskCancelled {
		t.mu.Unlock()
		return
	}
	t.status = status
	t.message = message
	t.result = res
	t.err = err
	t.finished = time.Now()
	t.inputRequests = nil
	t.mu.Unlock()
	t.pushSnapshot()
}

// Snapshot builds the wire payload.
func (t *Task) Snapshot() mcp.TaskSnapshot {
	t.mu.Lock()
	defer t.mu.Unlock()
	s := mcp.TaskSnapshot{
		TaskID:        t.id,
		Status:        t.status,
		StatusMessage: t.message,
		CreatedAt:     t.createdAt.UTC().Format(time.RFC3339),
		TTLms:         t.ttlMs,
		PollInterval:  t.pollMs,
	}
	if t.inputRequests != nil {
		s.InputRequests = t.inputRequests
	}
	if t.result != nil {
		s.Result = t.result
	}
	s.Error = t.err
	return s
}

func (t *Task) pushSnapshot() {
	if t.notifyFunc != nil {
		t.notifyFunc(t.Snapshot())
	}
}

func newTaskID() string {
	buf := make([]byte, 12)
	if _, err := rand.Read(buf); err != nil {
		return fmt.Sprintf("task-%d", time.Now().UnixNano())
	}
	return hex.EncodeToString(buf)
}
