package bridge

// InjectBridgeForTest wires an already-connected bridge into the hub
// (used by the end-to-end simulator test; production code uses Connect).
func (h *Hub) InjectBridgeForTest(b *Bridge) {
	h.mu.Lock()
	h.bridge = b
	h.mu.Unlock()
}
