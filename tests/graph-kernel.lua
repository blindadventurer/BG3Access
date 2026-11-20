--[[
  Ported from X4Access; see docs/graph-kernel.md for provenance.
  SPDX-License-Identifier: MIT

MIT License

Copyright (c) 2026 Alex

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
]]

--[[
  Conformance tests for the Graph kernel (lua/a11y-graph.lua).

  Run with `just test`, using the same Lua dialect as BG3 Script Extender.

  These are translations of the specification's 50-test kernel suite, scoped to what
  this port implements. They load ONLY the kernel -- no stub engine, no ffi, no X4
  globals. That is the point: the spec (§10.1) says the kernel/host boundary should be
  enforced mechanically, and "the test file compiles the kernel standalone" is how the
  C# ports do it. If this file ever needs stub_engine, something engine-shaped has
  leaked into the kernel.

  Numbered comments in brackets cite the specification section under test.
]]

local root = assert(arg[1], "repository root is required")

-- Only standard Lua functions are available to the kernel. Record forbidden reads
-- even when a kernel pcall catches the error; no engine dependency may pass silently.
local violations = {}
local allowed = {
    assert = assert, error = error, ipairs = ipairs, pairs = pairs,
    pcall = pcall, setmetatable = setmetatable, tostring = tostring, type = type,
    math = math, string = string, table = table,
}
local function forbidden(operation, name)
    local message = operation .. " global " .. tostring(name)
    violations[#violations + 1] = message
    error("Graph kernel must be independent of the host: " .. message, 2)
end
local environment = setmetatable({}, {
    __index = function(_, name)
        local value = allowed[name]
        if value == nil then forbidden("read", name) end
        return value
    end,
    __newindex = function(_, name) forbidden("write", name) end,
})
local K = assert(loadfile(root .. "/lua/a11y-graph.lua", "t", environment))()

-- ============================================================ harness

local failures, checks = 0, 0

local function check(name, got, want)
	checks = checks + 1
	if got ~= want then
		failures = failures + 1
		print(string.format("FAIL  %s\n        got:  %s\n        want: %s",
			name, tostring(got), tostring(want)))
	else
		print("ok    " .. name)
	end
end

-- A node's outgoing edge in one direction, as a key, for readable expectations.
local function edge(render, key, dir)
	local n = render.nodes[key]
	local e = n and n[dir]
	return e and e.dest or "<none>"
end

local function keys(list)
	return table.concat(list, " ")
end

-- The shorthand every case below uses: one label part, nothing else.
local function vt(label, extra)
	local v = { announcements = { K.part(label, "label") } }
	for k, val in pairs(extra or {}) do v[k] = val end
	return v
end

-- ============================================================ §4.1 menu-mode wiring

do
	local b = K.newBuilder()
	b:beginStop("s"):add("a", vt("A")):add("b", vt("B")):add("c", vt("C"))
	local r = b:build()

	check("plain menu chains down", edge(r, "a", "down"), "b")
	check("plain menu chains up", edge(r, "c", "up"), "b")
	check("plain menu has no horizontal edges", edge(r, "a", "right"), "<none>")
	check("top of a plain menu has no up edge", edge(r, "a", "up"), "<none>")
end

do
	local b = K.newBuilder()
	b:beginStop("s")
	b:beginRow():add("a", vt("A")):add("b", vt("B")):endRow()
	local r = b:build()

	check("row members chain right", edge(r, "a", "right"), "b")
	check("row members chain left", edge(r, "b", "left"), "a")
	check("row members have no vertical edge alone", edge(r, "a", "down"), "<none>")
end

do
	-- [§4.1] Adjacent rows sharing a non-nil row key preserve the column.
	local b = K.newBuilder()
	b:beginStop("s")
	b:beginRow("grid"):add("a1", vt("A1")):add("a2", vt("A2")):endRow()
	b:beginRow("grid"):add("b1", vt("B1")):add("b2", vt("B2")):endRow()
	local r = b:build()

	check("column preserved downward", edge(r, "a2", "down"), "b2")
	check("column preserved upward", edge(r, "b2", "up"), "a2")
end

do
	-- Rows with different keys: vertical lands on the row's FIRST item.
	local b = K.newBuilder()
	b:beginStop("s")
	b:beginRow("one"):add("a1", vt("A1")):add("a2", vt("A2")):endRow()
	b:beginRow("two"):add("b1", vt("B1")):add("b2", vt("B2")):endRow()
	local r = b:build()

	check("unpaired rows land on the first item", edge(r, "a2", "down"), "b1")
end

do
	-- [§4.3] Arrows never cross a Tab-stop.
	local b = K.newBuilder()
	b:beginStop("one"):add("a", vt("A"))
	b:beginStop("two"):add("b", vt("B"))
	local r = b:build()

	check("arrows do not cross a stop", edge(r, "a", "down"), "<none>")
	check("stops are recorded in declaration order", keys(r.stops), "one two")
end

do
	-- [§4.1] Interleaved raw content BREAKS the vertical chain, or the raw block
	-- becomes an unreachable island.
	local b = K.newBuilder()
	b:beginStop("s"):add("a", vt("A"))
	b:addNode("raw", vt("Raw"))
	b:add("c", vt("C"))
	local r, err = b:build()

	check("a mixed stop is refused rather than mis-stitched",
		r == nil and (err or ""):match("mode%-boundary") ~= nil, true)
end

-- ============================================================ §4.7 build validation

do
	local b = K.newBuilder()
	b:beginStop("s"):beginRow():endRow()
	local r, err = b:build()
	check("an empty row is an error", r == nil and (err or ""):match("empty row") ~= nil, true)
end

do
	local b = K.newBuilder()
	b:beginStop("s"):add("a", { announcements = {} })
	local r, err = b:build()
	check("a node with no parts is an error", r == nil and (err or ""):match("no announcement") ~= nil, true)
end

do
	local b = K.newBuilder()
	b:beginStop("s"):add("a", vt("A")):add("a", vt("Again"))
	local r, err = b:build()
	check("a duplicate control id is an error", r == nil and (err or ""):match("duplicate control id") ~= nil, true)
end

do
	local b = K.newBuilder()
	b:beginStop("s"):beginRow():add("a", vt("A"))
	b:beginStop("t")
	b:endRow()
	local r, err = b:build()
	check("beginStop inside an open row is an error", r == nil and (err or ""):match("inside an open row") ~= nil, true)
end

do
	local r, err = K.newBuilder():build()
	check("a build that declared nothing returns nil", r, nil)
	check("and it is not an error", err, nil)
end

do
	local b = K.newBuilder()
	b:beginStop("s"):add("a", vt("A")):add("b", vt("B")):setStart("nosuch")
	local r = b:build()
	check("a dangling start key falls back to the first declared", r.startKey, "a")
end

-- ============================================================ §4.4 contexts and groups

do
	local b = K.newBuilder()
	b:beginStop("s")
	b:pushContext("Basic", "list"):add("a", vt("A")):popContext()
	local r = b:build()

	check("a context is not a node", r.nodes["/Basic"], nil)
	check("a context is not in the order", keys(r.order), "a")
	check("but it is on the parent chain", r.nodes.a.parent.id.key, "/Basic")
	check("and it is not focusable", r.nodes.a.parent.focusable, false)
end

do
	local st = K.newState()
	local b = K.newBuilder(st)
	b:beginStop("s")
	b:beginGroup("g", vt("Group"))          -- collapsed: nothing persisted, no explicit arg
	b:add("child", vt("Child"))
	b:endGroup()
	local r = b:build()

	check("a collapsed group emits itself", r.nodes.g ~= nil, true)
	check("and suppresses its children", r.nodes.child, nil)
	check("and reports itself collapsed", r.nodes.g.expanded, false)
end

do
	local st = K.newState()
	st.expanded.g = true
	local b = K.newBuilder(st)
	b:beginStop("s")
	b:beginGroup("g", vt("Group"))
	b:add("child", vt("Child"))
	b:endGroup()
	local r = b:build()

	check("an expanded group emits its children", r.nodes.child ~= nil, true)
	check("with the group as parent", r.nodes.child.parent.id.key, "g")
	check("isExpanded reports the persistent state", K.newBuilder(st):isExpanded("g"), true)
end

-- ============================================================ §4.6 position stamping

do
	local b = K.newBuilder()
	b:beginStop("s")
	b:pushContext("Basic"):add("a", vt("A")):add("b", vt("B")):add("c", vt("C")):popContext()
	local r = b:build()

	check("single-item rows are numbered in their run", r.nodes.b.positionIndex, 2)
	check("with the run's length as the count", r.nodes.b.positionCount, 3)
end

do
	-- Siblings share (parent, stop): two contexts number independently.
	local b = K.newBuilder()
	b:beginStop("s")
	b:pushContext("One"):add("a", vt("A")):add("b", vt("B")):popContext()
	b:pushContext("Two"):add("c", vt("C")):popContext()
	local r = b:build()

	check("a second context restarts the count", r.nodes.c.positionIndex, 1)
	check("and has its own total", r.nodes.c.positionCount, 1)
	check("the first context is unaffected", r.nodes.b.positionCount, 2)
end

do
	-- [§4.6, Appendix B 3] Stamping MUST segment at the same breaks the navigation
	-- chain does, or "n of m" spans nodes arrows cannot traverse between.
	local b = K.newBuilder()
	b:beginStop("one"):add("a", vt("A")):add("b", vt("B"))
	b:beginStop("two"):add("c", vt("C"))
	local r = b:build()

	check("a new stop starts a new run", r.nodes.c.positionCount, 1)
end

do
	local b = K.newBuilder()
	b:beginStop("s")
	b:beginRow():add("a", vt("A")):add("b", vt("B")):endRow()
	local r = b:build()

	check("multi-item row members are numbered within the row", r.nodes.b.positionIndex, 2)
	check("out of the row's width", r.nodes.b.positionCount, 2)
end

do
	local b = K.newBuilder()
	b:beginStop("s")
	b:pushContext("Ctx", nil, false):add("a", vt("A")):add("b", vt("B")):popContext()
	local r = b:build()

	check("positions=false suppresses single-item stamping", r.nodes.b.positionCount, 0)
end

-- ============================================================ §5.1 the total order

do
	local b = K.newBuilder()
	b:beginStop("s")
	b:beginRow("g"):add("a1", vt("A1")):add("a2", vt("A2")):endRow()
	b:beginRow("g"):add("b1", vt("B1")):add("b2", vt("B2")):endRow()
	b:beginStop("t"):add("z", vt("Z"))
	local r = b:build()

	-- Down-right: a1 a2 (right), then the down fringe b1 b2, then the append step
	-- picks up the second stop.
	check("down-right visits reading order then appends", keys(K.computeOrder(r)), "a1 a2 b1 b2 z")
end

-- ============================================================ §5.2 reconciliation

local function graphOf(buildFn, st)
	st = st or K.newState()
	return K.newGraph(function()
		local b = K.newBuilder(st)
		buildFn(b)
		return (b:build())
	end, st)
end

do
	-- Tier 2: the backing object was rebuilt, the key survived.
	local objA = {}
	local g = graphOf(function(b)
		b:beginStop("s"):add(K.id("a", objA), vt("A")):add("b", vt("B"))
	end)
	g:rerender()
	g:move("down")
	check("tier 2 holds focus across a rebuild", g.state.curKey.key, "b")
	g:rerender()
	check("and again on the next render", g.state.curKey.key, "b")
end

do
	-- Tier 1: the object MOVED -- its structural key changed under it.
	local obj = {}
	local suffix = "1"
	local st = K.newState()
	local g = K.newGraph(function()
		local b = K.newBuilder(st)
		b:beginStop("s"):add("top", vt("Top")):add(K.id("row" .. suffix, obj), vt("Row"))
		return (b:build())
	end, st)
	g:rerender()
	g:move("down")
	check("focus is on the referenced node", g.state.curKey.key, "row1")
	suffix = "2"
	g:rerender()
	check("tier 1 follows the object to its new key", g.state.curKey.key, "row2")
end

do
	-- [§5.2] The tie-break is normative: several nodes legitimately share a backing
	-- object, and without it the region becomes unwalkable.
	local obj = {}
	local st = K.newState()
	local g = K.newGraph(function()
		local b = K.newBuilder(st)
		b:beginStop("s")
		b:beginRow("r"):add(K.id("cell1", obj), vt("One")):add(K.id("cell2", obj), vt("Two")):endRow()
		return (b:build())
	end, st)
	g:rerender()
	g:move("right")
	check("moving within a shared-reference row lands on cell2", g.state.curKey.key, "cell2")
	g:rerender()
	check("and the tie-break keeps it there", g.state.curKey.key, "cell2")
end

do
	-- Nearest survivor: walk BACKWARD through the previous order.
	local present = true
	local st = K.newState()
	local g = K.newGraph(function()
		local b = K.newBuilder(st)
		b:beginStop("s"):add("a", vt("A")):add("b", vt("B"))
		if present then b:add("c", vt("C")) end
		return (b:build())
	end, st)
	g:rerender()
	g:move("down"); g:move("down")
	check("focus reached the last node", g.state.curKey.key, "c")
	present = false
	g:rerender()
	check("nearest survivor walks backward", g.state.curKey.key, "b")
end

do
	-- First render lands on the SELECTED member of the start node's stop, not the top.
	local g = graphOf(function(b)
		b:beginStop("s")
		b:add("a", vt("A"))
		b:add("b", { announcements = { K.part("B", "label"), K.part("selected", "selected") } })
		b:add("c", vt("C"))
	end)
	g:rerender()
	check("initial focus resolves to the selected member", g.state.curKey.key, "b")
end

do
	local g = graphOf(function(b) b:beginStop("s"):add("a", vt("A")):add("b", vt("B")) end)
	g:rerender()
	check("with no selected member it is the start node", g.state.curKey.key, "a")
end

-- ============================================================ §5.3 operations

do
	local g = graphOf(function(b) b:beginStop("s"):add("a", vt("A")):add("b", vt("B")):add("c", vt("C")) end)
	g:rerender()
	local m = g:moveToEdge("down")
	check("moveToEdge repeats until stuck", m.to, "c")
	local n = g:moveToEdge("down")
	check("and reports no move at the edge", n.changed, false)
end

do
	local g = graphOf(function(b)
		b:beginStop("one"):add("a", vt("A")):add("b", vt("B"))
		b:beginStop("two"):add("z", vt("Z"))
	end)
	g:rerender()
	g:move("down")                      -- remember b in stop "one"
	g:focusStop("two")
	check("focusStop lands in the other stop", g.state.curKey.key, "z")
	g:focusStop("one")
	check("and returns to the remembered position", g.state.curKey.key, "b")
end

do
	local g = graphOf(function(b)
		b:beginStop("one"):add("a", vt("A"))
		b:beginStop("two")
		b:add("x", vt("X"))
		b:add("y", { announcements = { K.part("Y", "label"), K.part("current", "selected") } })
	end)
	g:rerender()
	g:focusStop("two")
	check("an unvisited stop lands on its selected member", g.state.curKey.key, "y")
end

do
	-- [Appendix B 1] Home/End must filter by (parent, stop). Root-level nodes all
	-- share the null parent, so a parent-only match would scan every stop.
	local g = graphOf(function(b)
		b:beginStop("one"):add("a", vt("A")):add("b", vt("B"))
		b:beginStop("two"):add("z", vt("Z"))
	end)
	g:rerender()
	g:move("down")
	local m = g:moveToSiblingEdge(false)
	check("sibling edge stays inside the stop", m.to, "b")
end

-- ============================================================ §5.3 tree semantics

do
	-- Group headers chain vertically like rows; children number within their group.
	local st = K.newState()
	local g = K.newGraph(function()
		local b = K.newBuilder(st)
		b:beginStop("s")
		b:beginGroup("g1", vt("First"), true)
		b:add("a", vt("A"))
		b:add("b", vt("B"))
		b:endGroup()
		b:beginGroup("g2", vt("Second"), false)
		b:add("c", vt("C"))
		b:endGroup()
		return (b:build())
	end, st)
	g:rerender()
	check("a header starts the stop", g.state.curKey.key, "g1")
	g:move("down"); g:move("down"); g:move("down")
	check("Down runs through children into the next header", g.state.curKey.key, "g2")
	check("headers number among headers", g:node("g2").positionIndex .. "/" .. g:node("g2").positionCount, "2/2")
	check("children number within their group", g:node("b").positionIndex .. "/" .. g:node("b").positionCount, "2/2")
	g:move("up")
	check("Up returns to the previous group's last child", g.state.curKey.key, "b")
end

do
	local st = K.newState()
	local g = K.newGraph(function()
		local b = K.newBuilder(st)
		b:beginStop("s")
		b:beginGroup("g", vt("Group"))
		b:add("c1", vt("Child one"))
		b:add("c2", vt("Child two"))
		b:endGroup()
		return (b:build())
	end, st)
	g:rerender()

	local r1 = g:treeRight()
	check("treeRight expands a collapsed group", r1.kind, "expanded")
	check("and the children appear", g:node("c1") ~= nil, true)

	local r2 = g:treeRight()
	check("treeRight then descends to the first child", r2.kind, "descended")
	check("landing on it", g.state.curKey.key, "c1")

	local r3 = g:treeRight()
	check("treeRight on a leaf inside a tree reports leaf", r3.kind, "leaf")

	local r4 = g:treeLeft()
	check("treeLeft ascends to the header", r4.kind, "ascended")
	check("landing on the group", g.state.curKey.key, "g")

	local r5 = g:treeLeft()
	check("treeLeft collapses the expanded group", r5.kind, "collapsed")
	check("focus stays on the header by identity", g.state.curKey.key, "g")
	check("and the children are gone", g:node("c1"), nil)
end

do
	-- "Never leave a silently-empty expanded node."
	local st = K.newState()
	local g = K.newGraph(function()
		local b = K.newBuilder(st)
		b:beginStop("s")
		b:beginGroup("g", vt("Group"))
		b:endGroup()
		return (b:build())
	end, st)
	g:rerender()
	local r = g:treeRight()
	check("expanding to nothing reports emptyGroup", r.kind, "emptyGroup")
	check("and auto-recollapses", st.expanded.g, false)
end

do
	local g = graphOf(function(b) b:beginStop("s"):add("a", vt("A")) end)
	g:rerender()
	check("tree ops outside a tree report none", g:treeLeft().kind, "none")
end

-- ============================================================ §5.3 behaviour invokers

do
	local fired = 0
	local g = graphOf(function(b)
		b:beginStop("s"):add("a", vt("A", { onActivate = function() fired = fired + 1 end }))
		b:add("b", vt("B"))
	end)
	g:rerender()
	check("activate runs the slot", g:activate(), true)
	check("exactly once", fired, 1)
	g:move("down")
	check("and reports false where there is no slot", g:activate(), false)
end

do
	local seen
	local g = graphOf(function(b)
		b:beginStop("s"):add("a", vt("A", { onAdjust = function(sign, large) seen = sign .. "/" .. tostring(large) end }))
	end)
	g:rerender()
	check("tryAdjust reaches the slot", g:tryAdjust(1, false), true)
	check("with its arguments", seen, "1/false")
end

-- ============================================================ §6.1 effective parts

local function spoken(node)
	local out = {}
	for _, p in ipairs(K.effectiveParts(node)) do out[#out + 1] = K.resolve(p) or "" end
	return table.concat(out, "|")
end

do
	local t = K.defineType({ key = "test.button", order = { "label", "role" },
	                         common = { K.part("button", "role") } })
	local b = K.newBuilder()
	b:beginStop("s"):add("a", { controlType = t, announcements = { K.part("Start", "label") } })
	local r = b:build()

	check("common parts merge and the kind order applies", spoken(r.nodes.a), "Start|button")
end

do
	local t = K.defineType({ key = "test.override", order = { "label", "role" },
	                         common = { K.part("button", "role") } })
	local b = K.newBuilder()
	b:beginStop("s"):add("a", { controlType = t,
		announcements = { K.part("Start", "label"), K.part("link", "role") } })
	local r = b:build()

	check("a node part overrides the common part of its kind", spoken(r.nodes.a), "Start|link")
end

do
	local t = K.defineType({ key = "test.kindless", order = { "label" },
	                         common = { K.part("always") } })
	local b = K.newBuilder()
	b:beginStop("s"):add("a", { controlType = t, announcements = { K.part("Start", "label") } })
	local r = b:build()

	check("a kindless common part can never be overridden", spoken(r.nodes.a), "Start|always")
end

do
	-- [§3.3] A type with common parts and NO order speaks role before label. The spec
	-- records this as a trap, not a feature -- the test pins the documented behaviour.
	local t = { key = "test.noorder", order = nil, common = { K.part("button", "role") } }
	local b = K.newBuilder()
	b:beginStop("s"):add("a", { controlType = t, announcements = { K.part("Start", "label") } })
	local r = b:build()

	check("no order means role before label", spoken(r.nodes.a), "button|Start")
end

do
	local t = K.defineType({ key = "test.filtered", order = { "label", "role" },
	                         common = { K.part("button", "role") } })
	K.hooks.partFilter = function(typeKey, kind) return not (typeKey == "test.filtered" and kind == "role") end
	local b = K.newBuilder()
	b:beginStop("s"):add("a", { controlType = t, announcements = { K.part("Start", "label") } })
	local r = b:build()

	check("the part filter suppresses a kind", spoken(r.nodes.a), "Start")
	K.hooks.partFilter = nil
end

-- ============================================================ §6.2 path diffing

K.hooks.positionText = function(i, n) return i .. " of " .. n end
K.hooks.expandedStateText = function(e) return e and "expanded" or "collapsed" end

do
	local b = K.newBuilder()
	b:beginStop("s")
	b:add("out", vt("Outside"))
	b:pushContext("Basic Tutorials", "list"):add("a", vt("Flight")):add("b", vt("Docking")):popContext()
	local r = b:build()

	check("entering a context reads the context then the control",
		K.compose(r, "out", "a"), "Basic Tutorials, list, Flight, 1 of 2")
	check("a sibling move reads just the control",
		K.compose(r, "a", "b"), "Docking, 2 of 2")
	check("leaving the context reads just the control",
		K.compose(r, "a", "out"), "Outside")
end

do
	-- Descending from a group header onto its own child re-announces NOTHING but the
	-- child: the group is on the child's chain AND is the from-node, so the common
	-- prefix swallows it.
	local st = K.newState()
	st.expanded.g = true
	local b = K.newBuilder(st)
	b:beginStop("s")
	b:beginGroup("g", vt("Weapons"))
	b:add("c", vt("Laser"))
	b:endGroup()
	local r = b:build()

	check("descending onto a child reads only the child", K.compose(r, "g", "c"), "Laser")
	check("the header reads its own expansion state", K.compose(r, nil, "g"), "Weapons, expanded")
end

do
	-- The dedupe rule kills "a 'Game difficulty' section wrapping the 'Game
	-- difficulty' control" double-reads.
	local b = K.newBuilder()
	b:beginStop("s")
	b:add("out", vt("Outside"))
	b:pushContext("Game difficulty"):add("a", vt("Game difficulty")):popContext()
	local r = b:build()

	check("a level whose label duplicates the next is skipped",
		K.compose(r, "out", "a"), "Game difficulty")
end

do
	-- The other half of the rule: the next label BEGINS "label,".
	local b = K.newBuilder()
	b:beginStop("s")
	b:add("out", vt("Outside"))
	b:pushContext("Shields"):add("a", vt("Shields, Mk2")):popContext()
	local r = b:build()

	check("or begins with the outer label and a comma",
		K.compose(r, "out", "a"), "Shields, Mk2")
end

do
	local b = K.newBuilder()
	b:beginStop("s"):addNode("a", vt("A")):addNode("b", vt("B"))
	b:connect("a", "right", "b", "detail pane")
	local r = b:build()
	local g = K.newGraph(function() return r end, K.newState())
	g:rerender()
	local m = g:move("right")

	check("a transition label is carried by the move", m.label, "detail pane")
	check("and prepended to the line", K.compose(r, "a", "b", m.label), "detail pane, B")
end

do
	local b = K.newBuilder()
	b:beginStop("s")
	b:add("a", vt("A", { speaksOwnPosition = true }))
	b:add("b", vt("B"))
	local r = b:build()

	check("speaksOwnPosition suppresses the auto position", K.leafText(r.nodes.a), "A")
	check("its sibling still gets one", K.leafText(r.nodes.b), "B, 2 of 2")
end

do
	local b = K.newBuilder()
	b:beginStop("s"):add("only", vt("Only"))
	local r = b:build()
	check("a position of one is not announced", K.leafText(r.nodes.only), "Only")
end

do
	local b = K.newBuilder()
	b:beginStop("s")
	b:add("out", vt("Outside"))
	b:pushContext("Basic", "list"):add("a", vt("Flight")):add("b", vt("Docking")):popContext()
	local r = b:build()

	check("where-am-I always reads the whole chain",
		K.composeFull(r, "b"), "Basic, list, Docking, 2 of 2")
end

-- ============================================================ §7.9 fault isolation

do
	local b = K.newBuilder()
	b:beginStop("s"):add("a", { announcements = {
		K.part(function() error("host threw") end, "label"),
		K.part("survivor", "value"),
	} })
	local r = b:build()

	check("a throwing part reads as absent, not as a crash", K.leafText(r.nodes.a), "survivor")
end

do
	local g = K.newGraph(function() error("build threw") end, K.newState())
	local r = g:rerender()
	check("a throwing build renders nothing this frame", r, nil)
	check("and the move it was driving reports nothing", g:move("down"), nil)
end

-- ============================================================

print(string.format("\n%d/%d checks passed", checks - failures, checks))
assert(#violations == 0, table.concat(violations, "\n"))
-- A standalone Lua interpreter ignores the chunk's boolean return value. Raise
-- on failure so CTest receives a nonzero exit status.
assert(failures == 0, string.format("%d graph checks failed", failures))
print("Graph kernel host boundary passed")
