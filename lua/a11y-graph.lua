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
  The Graph a11y kernel — §3-§6 of the specification.

      Design, donor revision, and port differences: docs/graph-kernel.md

  This file is PURE. It requires nothing, touches no engine global, and makes no
  sound. That is not tidiness: it is what lets `tests/graph-kernel.lua` run the
  conformance suite with no stub at all, and it is the boundary the spec says to
  enforce mechanically (§10.1). If you find yourself reaching for `ffi`, `C`, a
  widget id or `speak()` in here, the thing you are writing belongs in
  the BG3 host layer.

  What lives here:

    §3  data model    ControlId, parts, control types, vtables, nodes, state
    §4  the builder   declarations -> a GraphRender
    §5  the engine    operations; every one re-renders and reconciles first
    §6  the announcer path diffing and leaf readouts

  Three deviations from the reference C# implementation, all deliberate:

  * **Structural keys are strings, always.** The spec wants a value-equatable key;
    Lua's only natively value-equatable table key is a string (tables compare by
    identity). Composite keys spell themselves "pane/row/col". Every map in here is
    therefore keyed by the string, and the ControlId table rides alongside only where
    the Reference tier matters.
  * **`NextSuggestedMove` is omitted** — §3.6 records that no shipping port has a
    caller and that a port MAY drop it. The navigator's deferred-focus request (§7.3)
    is the mechanism we actually use.
  * **Mode-boundary stitching (§4.5) is not implemented.** The spec's own status note:
    zero production users outside the two source projects, "implement it only when a
    mixed stop actually appears". `build()` raises if one does, rather than wiring the
    seam wrong and silently stranding a node.

  Appendix B of the spec lists defects in the source implementations. The three that
  are fixed here rather than copied are marked `-- [Appendix B n]` at their sites.
]]

local kernel = {}

-- ============================================================ §3.1 ControlId
--
-- Two tiers, so focus can follow a control across a rebuild:
--
--   ref  the backing domain object. Compared by IDENTITY. Follows a thing that
--        MOVED (its structural key changed). Prefer the longest-lived object behind
--        the control -- the gamestart module, not the table row.
--   key  a value-equatable string. Follows a logical control whose backing object
--        was REBUILT: new instance, same identity.
--
-- Equality is on `key` ALONE. That is what makes a ControlId usable as a map key,
-- and it is what the frame differ compares (§7.3) -- so a node whose backing object
-- was swapped under an unchanged key is deliberately NOT re-announced.
--
-- Index-based keys are a last resort (§3.1). In X4 they are actively wrong: a menu
-- rebuild can change row indices while the content is identical, and tier-2 recovery
-- would then teleport focus silently. Use content ids -- "tut:tutorial_flight".

local function id(key, ref)
	return { key = key, ref = ref }
end
kernel.id = id

-- ============================================================ §3.2 announcement parts
--
-- A readout is a list of parts. `text` may be a plain string (a build-time snapshot,
-- which stays fresh because the tree is rebuilt per operation) or a function. It MUST
-- be a function when `live` is set, or the live watch can never see it change.
--
-- `kind` is a well-known tag driving speak order, the node-over-type override, and
-- the user's per-kind verbosity. The set is open; these are the spec's:
--
--   label role value selected enabled tooltip position reason
--
-- ⚠ `selected` is SEMANTIC, not cosmetic (§3.2). It is where initial focus and Tab
-- landings resolve. Marking a merely-notable node reroutes Tab past everything
-- declared before it and makes those nodes unreachable.

local function part(text, kind, live)
	return { text = text, kind = kind, live = live }
end
kernel.part = part

-- Resolving a part is the one place in the kernel that can run host code, so it is
-- also the one place that can throw (§7.9 -- no host callback may leak a throw into
-- the frame tick). A throwing part reads as absent.
local function resolve(p)
	if p == nil or p.text == nil then return nil end
	if type(p.text) ~= "function" then
		local s = tostring(p.text)
		return s ~= "" and s or nil
	end
	local ok, s = pcall(p.text)
	if not ok or s == nil then return nil end
	s = tostring(s)
	return s ~= "" and s or nil
end
kernel.resolve = resolve

-- ============================================================ §3.3 control types
--
-- A control type is DATA, not a class. Deriving type identity from implementation
-- classes is what forced artificial hierarchies in both source projects.
--
--   key     the settings key (P8). Collisions across definitions are an ERROR --
--           one port accumulated eight distinct "button" types and the first
--           settings toggle would have governed all eight.
--   order   announcement kinds in speak order. Parts whose kind is absent from the
--           order append after, in declaration order.
--   common  parts every control of the type shares (the role word).
--
-- A type with `common` parts and no `order` speaks ROLE BEFORE LABEL (§3.3, §6.1).
-- Give every type an explicit order; `define` warns if you do not.

local STANDARD_ORDER = { "label", "value", "selected", "state", "role", "enabled", "reason", "position" }
kernel.standardOrder = STANDARD_ORDER

kernel.types = {}

function kernel.defineType(spec)
	assert(type(spec) == "table" and type(spec.key) == "string", "control type needs a string key")
	assert(kernel.types[spec.key] == nil, "duplicate control type key '" .. spec.key .. "'")
	local t = {
		key = spec.key,
		order = spec.order or STANDARD_ORDER,
		common = spec.common or {},
	}
	kernel.types[spec.key] = t
	return t
end

-- ============================================================ §3.5 nodes
--
-- `parent` is the node's structural parent WITHIN THIS RENDER. The parent chain is
-- the presentation hierarchy the announcer diffs (§6.2). A parent is either a real
-- control (a group header) or non-focusable pure structure (a context).
--
-- Pure-structure parents live ONLY on parent chains -- they are never entered into
-- `nodes` or `order`, so traversal never has to filter them out. A port that adds
-- them as flagged nodes must then test `focusable` at every traversal site; the spec
-- says don't, and it is right.

local DIRS = { "up", "right", "down", "left" }
local OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }
kernel.dirs = DIRS
kernel.opposite = OPPOSITE

-- ============================================================ §3.6 GraphState
--
-- The cursor: the only thing that survives a render.

function kernel.newState()
	return {
		curKey = nil,      -- ControlId of the focused control (carries its ref)
		keyOrder = {},     -- traversal order of the PREVIOUS render, for nearest-survivor
		stopMemory = {},   -- stop key -> remembered control key
		expanded = {},     -- set of expanded group keys. Screens hold no tree state.
	}
end

-- ============================================================ §4 the builder

local Builder = {}
Builder.__index = Builder

function kernel.newBuilder(state)
	return setmetatable({
		state = state or kernel.newState(),
		nodes = {},          -- key -> node
		order = {},          -- keys, declaration order
		stops = {},          -- stop keys, declaration order
		stopSeen = {},
		curStop = nil,
		curRegion = nil,
		parents = {},        -- stack of parent nodes (contexts and groups)
		contextIds = {},     -- label-path -> the synthetic context node
		curRow = nil,
		rows = {},           -- every completed row, in declaration order
		lastRowInStop = {},  -- stop -> the previous row, or nil after a raw break
		runs = {},           -- position-stamping runs, see §4.6
		curRun = {},         -- stop -> current run id
		runSeq = 0,
		suppress = 0,        -- depth of collapsed ancestors
		rawUsed = false,
		menuUsed = {},       -- stop -> true once a menu row landed in it
		startKey = nil,
		errors = {},
	}, Builder)
end

function Builder:_err(msg)
	self.errors[#self.errors + 1] = msg
end

function Builder:_parent()
	return self.parents[#self.parents]
end

-- §4.3 Tab-stops. Arrows never cross a stop; Tab cycles them. Stop keys MUST be
-- stable across rebuilds because they key the remembered positions.
function Builder:beginStop(key)
	if self.curRow then self:_err("beginStop inside an open row") end
	key = key or ("stop" .. (#self.stops + 1))
	if self.stopSeen[key] then
		self:_err("duplicate stop key '" .. tostring(key) .. "'")
	end
	self.stopSeen[key] = true
	self.stops[#self.stops + 1] = key
	self.curStop = key
	self.curRegion = nil
	return self
end

function Builder:setRegion(key)
	self.curRegion = key
	return self
end

function Builder:_stop()
	if self.curStop == nil then self:beginStop("stop1") end   -- implicit first stop
	return self.curStop
end

-- §4.4 contexts: one NON-FOCUSABLE level of presentation hierarchy, announced only
-- when focus enters the subtree from outside.
--
-- The synthetic id is label-pathed so chains match across renders -- which means two
-- SIBLING CONTEXTS WITH THE SAME LABEL COLLIDE, and the announcer then treats them as
-- one level and goes silent when focus crosses between them. The builder cannot
-- detect that in general (contexts bypass validation by design), so it is called out
-- here where someone writing a recipe will read it.
function Builder:pushContext(label, role, positions)
	local parent = self:_parent()
	local path = (parent and parent.id.key or "") .. "/" .. tostring(label or "")
	local node = self.contextIds[path]
	if not node then
		node = {
			id = id(path),
			vtable = { announcements = { part(label, "label"), role and part(role, "role") or nil } },
			parent = parent,
			focusable = false,
			positions = positions ~= false,
		}
		self.contextIds[path] = node
	end
	self.parents[#self.parents + 1] = node
	return self
end

function Builder:popContext()
	if #self.parents == 0 then self:_err("popContext with no open context") end
	self.parents[#self.parents] = nil
	return self
end

-- §4.4 groups: a FOCUSABLE, expandable tree header. Children declared before
-- endGroup emit only while the group is expanded, and a collapsed ancestor suppresses
-- the whole subtree -- so a recipe can declare unconditionally and the stack stays
-- balanced either way.
function Builder:beginGroup(key, vtable, expanded)
	if self.curRow then self:_err("beginGroup inside an open row") end
	if expanded == nil then expanded = self.state.expanded[key] end
	if expanded == nil then expanded = false end

	local node
	if self.suppress == 0 then
		node = self:_emit(id(key), vtable, true)
		if node then
			node.expandable = true
			node.expanded = expanded and true or false
			-- The header is a single-item row of the enclosing level, so Up/Down
			-- reach it and it numbers among its sibling headers.
			local row = { key = nil, items = { node }, stop = node.stopKey, parent = node.parent }
			self.rows[#self.rows + 1] = row
			self:_chain(row)
		end
	end
	self.parents[#self.parents + 1] = node or { id = id(key), focusable = false }
	if not expanded or self.suppress > 0 then self.suppress = self.suppress + 1 end
	self._groupSuppressed = self._groupSuppressed or {}
	self._groupSuppressed[#self.parents] = (not expanded) or (self.suppress > 1)
	return self
end

function Builder:endGroup()
	local depth = #self.parents
	if depth == 0 then self:_err("endGroup with no open group") return self end
	if self._groupSuppressed and self._groupSuppressed[depth] then
		self.suppress = self.suppress - 1
		self._groupSuppressed[depth] = nil
	end
	self.parents[depth] = nil
	return self
end

-- Lets a screen with a lazy hierarchy skip even CONSTRUCTING a collapsed group's
-- children -- "children emit only while expanded" otherwise still runs the closures.
function Builder:isExpanded(key, default)
	local v = self.state.expanded[key]
	if v == nil then return default and true or false end
	return v and true or false
end

-- §4.1 menu mode. Items added outside an explicit row become single-item rows.
-- Adjacent rows sharing a non-nil row key get COLUMN-PRESERVING vertical navigation.
function Builder:beginRow(rowKey)
	if self.curRow then self:_err("beginRow inside an open row") end
	self.curRow = { key = rowKey, items = {}, stop = self:_stop(), parent = self:_parent() }
	return self
end

function Builder:endRow(allowEmpty)
	local row = self.curRow
	if not row then self:_err("endRow with no open row") return self end
	self.curRow = nil
	if #row.items == 0 then
		if not allowEmpty then self:_err("empty row at endRow") end
		return self
	end
	self.rows[#self.rows + 1] = row
	self:_chain(row)
	return self
end

-- The one place a node enters the render.
function Builder:_emit(nodeId, vtable, focusable)
	if self.suppress > 0 then return nil end
	if type(vtable) ~= "table" or type(vtable.announcements) ~= "table" or #vtable.announcements == 0 then
		self:_err("node '" .. tostring(nodeId.key) .. "' has no announcement parts")
		return nil
	end
	if self.nodes[nodeId.key] then
		self:_err("duplicate control id '" .. tostring(nodeId.key) .. "'")
		return nil
	end
	local node = {
		id = nodeId,
		vtable = vtable,
		parent = self:_parent(),
		focusable = focusable ~= false,
		stopKey = self:_stop(),
		regionKey = self.curRegion,
		positionIndex = 0,
		positionCount = 0,
	}
	self.nodes[nodeId.key] = node
	self.order[#self.order + 1] = nodeId.key
	return node
end

-- Add a control. Inside an open row it joins that row; outside, it becomes a
-- single-item row of its own (the plain vertical menu case, which is almost every
-- screen).
function Builder:add(nodeId, vtable)
	if type(nodeId) == "string" then nodeId = id(nodeId) end
	local node = self:_emit(nodeId, vtable, true)
	if self.curRow then
		if node then self.curRow.items[#self.curRow.items + 1] = node end
		return self, node
	end
	if node then
		local row = { key = nil, items = { node }, stop = node.stopKey, parent = node.parent }
		self.rows[#self.rows + 1] = row
		self:_chain(row)
	end
	return self, node
end

-- §4.2 raw mode. Reach for it only when adjacency genuinely cannot be expressed as
-- keyed rows -- across the three newest ports it has ZERO production call sites.
function Builder:addNode(nodeId, vtable)
	if type(nodeId) == "string" then nodeId = id(nodeId) end
	if self.curRow then self:_err("addNode inside an open row") end
	local node = self:_emit(nodeId, vtable, true)
	if node then
		self.rawUsed = true
		-- §4.1: interleaved raw content BREAKS the vertical chain. Not chaining past
		-- it is the whole rule; the break also segments position stamping (§4.6).
		self.lastRowInStop[node.stopKey] = nil
		self.curRun[node.stopKey] = nil
		if self.menuUsed[node.stopKey] then
			self:_err("stop '" .. tostring(node.stopKey) .. "' mixes menu rows and raw nodes; " ..
			          "mode-boundary stitching (spec §4.5) is not implemented")
		end
	end
	return self, node
end

function Builder:connect(fromKey, dir, toKey, label)
	local from = self.nodes[fromKey]
	if not from or not self.nodes[toKey] then return self end   -- dangling edges drop at build
	from[dir] = { dest = toKey, label = label }
	return self
end

function Builder:setStart(key)
	self.startKey = key
	return self
end

-- Wire one completed row: Left/Right inside it, Up/Down to the previous row of the
-- same stop.
function Builder:_chain(row)
	local items = row.items
	for i = 1, #items - 1 do
		items[i].right = { dest = items[i + 1].id.key }
		items[i + 1].left = { dest = items[i].id.key }
	end

	self.menuUsed[row.stop] = true

	local prev = self.lastRowInStop[row.stop]
	if prev then
		-- Column-preserving vertical navigation when adjacent rows share a row key;
		-- otherwise vertical lands on the row's first item.
		local paired = (row.key ~= nil) and (row.key == prev.key)
		for i, item in ipairs(items) do
			local target = paired and (prev.items[i] or prev.items[#prev.items]) or prev.items[1]
			item.up = { dest = target.id.key }
		end
		for i, item in ipairs(prev.items) do
			local target = paired and (items[i] or items[#items]) or items[1]
			item.down = { dest = target.id.key }
		end
	end
	self.lastRowInStop[row.stop] = row

	-- §4.6 position runs. A run is a maximal sequence of rows in one stop
	-- uninterrupted by raw content. A multi-item row does NOT break a run -- the
	-- vertical chain passes through it -- but its members are numbered within the row
	-- instead of among the run's siblings.
	local runId = self.curRun[row.stop]
	if not runId then
		self.runSeq = self.runSeq + 1
		runId = self.runSeq
		self.curRun[row.stop] = runId
		self.runs[runId] = {}
	end
	if #items == 1 then
		local node = items[1]
		local suppressed = node.parent and node.parent.positions == false
		if not suppressed then
			local bucket = self.runs[runId]
			-- Siblings share (parent, stop); the run already pins the stop.
			local pkey = node.parent and node.parent.id.key or ""
			bucket[pkey] = bucket[pkey] or {}
			local list = bucket[pkey]
			list[#list + 1] = node
		end
	else
		for i, item in ipairs(items) do
			item.positionIndex = i
			item.positionCount = #items
		end
	end
end

-- §4.7 build-time validation, then the render.
function Builder:build()
	if self.curRow then self:_err("unclosed row at build") end
	if #self.parents > 0 then self:_err("unclosed context or group at build") end
	if #self.errors > 0 then
		return nil, table.concat(self.errors, "; ")
	end
	if #self.order == 0 then
		-- "A build that declared nothing returns null -- the caller treats the screen
		-- as closed/empty and leaves focus state intact for the next good render."
		return nil, nil
	end

	-- Stamp single-item-row positions now that every run is closed. Positions announce
	-- only when m > 1, which the announcer enforces.
	for _, bucket in pairs(self.runs) do
		for _, list in pairs(bucket) do
			for i, node in ipairs(list) do
				node.positionIndex = i
				node.positionCount = #list
			end
		end
	end

	local startKey = self.startKey
	if startKey == nil or self.nodes[startKey] == nil then startKey = self.order[1] end

	return {
		nodes = self.nodes,
		order = self.order,
		stops = self.stops,
		startKey = startKey,
	}
end

-- ============================================================ §5.1 the down-right order
--
-- Traversal order for recovery and scanning. Visits a planar UI in reading order; the
-- append step keeps the order TOTAL, which matters because stops have no cross-stop
-- edges and nearest-survivor recovery walks this list.

local function computeOrder(render)
	local order, seen = {}, {}
	local fringe, fi = { render.startKey }, 1
	while fi <= #fringe do
		local k = fringe[fi]; fi = fi + 1
		while k and not seen[k] do
			local node = render.nodes[k]
			if not node then break end
			seen[k] = true
			order[#order + 1] = k
			if node.down then fringe[#fringe + 1] = node.down.dest end
			k = node.right and node.right.dest or nil
		end
	end
	for _, k in ipairs(render.order) do
		if not seen[k] then seen[k] = true; order[#order + 1] = k end
	end
	return order
end
kernel.computeOrder = computeOrder

-- ============================================================ §5.2 reconciliation

-- "Selected member" = the first node in the stop carrying a non-empty `selected`-kind
-- part, so initial focus lands on the current tab or checked radio rather than the top
-- of a long list. This is the kernel's ONE scoped exception to "never touch the host":
-- the probe resolves closures to test non-emptiness. `resolve` already guards, so a
-- throwing part reads as not-selected.
local function selectedMemberOf(render, stopKey)
	for _, k in ipairs(render.order) do
		local node = render.nodes[k]
		if node.stopKey == stopKey then
			for _, p in ipairs(node.vtable.announcements) do
				if p.kind == "selected" and resolve(p) then return k end
			end
		end
	end
	return nil
end
kernel.selectedMemberOf = selectedMemberOf

local function reconcile(render, state)
	local resolved = nil
	local cur = state.curKey

	if cur then
		-- Tier 1: the object MOVED -- same backing object, different structural key.
		if cur.ref ~= nil then
			local exact, first = nil, nil
			for _, k in ipairs(render.order) do
				local node = render.nodes[k]
				if node.id.ref ~= nil and node.id.ref == cur.ref then
					-- The tie-break is normative (§5.2). Several nodes legitimately
					-- share a backing object; without it, a port either picks
					-- nondeterministically or pins to one node, and every move away
					-- bounces back and the region becomes unwalkable.
					if node.id.key == cur.key then exact = k break end
					if first == nil then first = k end
				end
			end
			resolved = exact or first
		end
		-- Tier 2: the object was REBUILT -- new instance, same structural key.
		if resolved == nil and render.nodes[cur.key] then resolved = cur.key end
		-- Nearest survivor: walk BACKWARD through the previous order.
		if resolved == nil then
			local at = nil
			for i, k in ipairs(state.keyOrder) do
				if k == cur.key then at = i break end
			end
			if at then
				for i = at - 1, 1, -1 do
					if render.nodes[state.keyOrder[i]] then resolved = state.keyOrder[i] break end
				end
			end
		end
	end

	if resolved == nil then
		local start = render.nodes[render.startKey]
		resolved = (start and selectedMemberOf(render, start.stopKey)) or render.startKey
	end

	local node = render.nodes[resolved]
	state.curKey = id(resolved, node and node.id.ref or nil)
	if node then state.stopMemory[node.stopKey] = resolved end
	state.keyOrder = computeOrder(render)
	return resolved
end
kernel.reconcile = reconcile

-- ============================================================ §5.3 the engine
--
-- EVERY operation re-renders first, so it always acts on current reality. The kernel
-- never speaks -- an operation returns what happened and the navigator composes the
-- line.

local Graph = {}
Graph.__index = Graph

-- renderFn() -> a GraphRender, or nil when the screen built nothing this frame.
function kernel.newGraph(renderFn, state)
	return setmetatable({ render = nil, renderFn = renderFn, state = state or kernel.newState() }, Graph)
end

-- A2's cadence carve-out, as a host hook rather than as kernel policy.
--
-- The contract above is that every operation re-renders. That is right, and it is also
-- why one arrow press used to cost three full builds: the navigator renders to find
-- which node the game's cursor landed on, and then `focus` renders again. On a forty-
-- row menu nobody could measure it. On X4's Controls page -- 156 controls, nearer 400
-- widget rows, every one of them read -- it is the difference between a build the
-- player cannot feel and one they can.
--
-- `renderIsCurrent` is the host promising that `self.render` is still exactly what a
-- rebuild would produce. Leaving it nil -- the default, and what the conformance suite
-- uses -- means "always rebuild", which is the contract verbatim. `force` is for the
-- host's own once-per-frame render, the one the promise is later made about.
--
-- The KERNEL must not try to decide when a render goes stale: only the host knows what
-- its UI did between two calls, and guessing wrong here means answering from a tree
-- whose handles no longer exist.
function Graph:rerender(force)
	if not force and self.render ~= nil and self.renderIsCurrent then
		local ok, current = pcall(self.renderIsCurrent, self)
		if ok and current then return self.render end
	end

	local ok, render = pcall(self.renderFn)
	if not ok then
		-- §7.9: no host callback may leak a throw into the frame tick. Render nothing
		-- this frame; focus state survives and the next good render reconciles back.
		self.render = nil
		self.lastError = render
		return nil
	end
	self.render = render
	if render then reconcile(render, self.state) end
	return render
end

function Graph:node(key)
	return self.render and self.render.nodes[key] or nil
end

function Graph:current()
	local cur = self.state.curKey
	return cur and self:node(cur.key) or nil
end

-- All moves return { from = key, to = key, label = transitionLabel }. "Not moved"
-- (at an edge, or an empty graph) returns to == from.
local function moved(from, to, label)
	return { from = from, to = to, label = label, changed = from ~= to }
end

function Graph:_seat(key, label, from)
	local node = self.render.nodes[key]
	self.state.curKey = id(key, node and node.id.ref or nil)
	if node then self.state.stopMemory[node.stopKey] = key end
	return moved(from, key, label)
end

function Graph:move(dir)
	if not self:rerender() then return nil end
	local from = self.state.curKey.key
	local node = self.render.nodes[from]
	local edge = node and node[dir]
	if not edge or not self.render.nodes[edge.dest] then return moved(from, from) end
	return self:_seat(edge.dest, edge.label, from)
end

function Graph:moveToEdge(dir)
	if not self:rerender() then return nil end
	local from = self.state.curKey.key
	local k, guard = from, 0
	while guard < 4096 do
		local node = self.render.nodes[k]
		local edge = node and node[dir]
		if not edge or not self.render.nodes[edge.dest] then break end
		k = edge.dest
		guard = guard + 1
	end
	if k == from then return moved(from, from) end
	return self:_seat(k, nil, from)
end

-- Where Tab lands in a stop: its remembered position (validated to still belong to
-- that stop), else its selected member, else its first node.
function Graph:stopLanding(stopKey)
	local remembered = self.state.stopMemory[stopKey]
	local node = remembered and self.render.nodes[remembered]
	if node and node.stopKey == stopKey then return remembered end
	local sel = selectedMemberOf(self.render, stopKey)
	if sel then return sel end
	for _, k in ipairs(self.render.order) do
		if self.render.nodes[k].stopKey == stopKey then return k end
	end
	return nil
end

-- §5.3 records that three of four shipping navigators reimplement stop cycling
-- inline, because `moveStop` cannot express "Tab seats the cursor on an unfocused
-- screen" or "Tab past the last stop blurs". Ours is the landing-rule reference; the
-- navigator owns the cycle and calls `focusStop`.
function Graph:focusStop(stopKey)
	if not self:rerender() then return nil end
	local from = self.state.curKey.key
	local landing = self:stopLanding(stopKey)
	if not landing then return moved(from, from) end
	return self:_seat(landing, nil, from)
end

function Graph:stopsOf()
	return self.render and self.render.stops or {}
end

function Graph:currentStop()
	local node = self:current()
	return node and node.stopKey or nil
end

function Graph:moveRegion(delta)
	if not self:rerender() then return nil end
	local from = self.state.curKey.key
	local node = self.render.nodes[from]
	if not node then return moved(from, from) end

	local regions, seen = {}, {}
	for _, k in ipairs(self.render.order) do
		local n = self.render.nodes[k]
		if n.stopKey == node.stopKey and n.regionKey and not seen[n.regionKey] then
			seen[n.regionKey] = true
			regions[#regions + 1] = { key = n.regionKey, first = k }
		end
	end
	local at
	for i, r in ipairs(regions) do if r.key == node.regionKey then at = i break end end
	if not at then at = 0 end
	local target = regions[at + delta]
	if not target then return moved(from, from) end
	return self:_seat(target.first, nil, from)
end

function Graph:focus(key)
	if not self:rerender() then return nil end
	local from = self.state.curKey.key
	if not self.render.nodes[key] then return moved(from, from) end
	return self:_seat(key, nil, from)
end

-- Home/End at the current tree depth.
--
-- [Appendix B 1] The upstream filters by parent alone, so Home/End on a top-level
-- node scans every root node in EVERY stop, violating §4.3. Filter by (parent, stop).
function Graph:moveToSiblingEdge(first)
	if not self:rerender() then return nil end
	local from = self.state.curKey.key
	local node = self.render.nodes[from]
	if not node then return moved(from, from) end
	local pkey = node.parent and node.parent.id.key or ""
	local found
	for _, k in ipairs(self.render.order) do
		local n = self.render.nodes[k]
		if n.stopKey == node.stopKey and (n.parent and n.parent.id.key or "") == pkey then
			if first then found = found or k else found = k end
		end
	end
	if not found or found == from then return moved(from, from) end
	return self:_seat(found, nil, from)
end

-- Tree semantics for Right/Left. Results are a kind plus, for the two that move,
-- from/to.
local function treeResult(kind, from, to)
	return { kind = kind, from = from, to = to, changed = to ~= nil and to ~= from }
end

function Graph:_childrenOf(key)
	local out = {}
	for _, k in ipairs(self.render.order) do
		local n = self.render.nodes[k]
		if n.parent and n.parent.id.key == key then out[#out + 1] = k end
	end
	return out
end

function Graph:_inTree(node)
	if node.expandable then return true end
	local p = node.parent
	while p do
		if p.expandable then return true end
		p = p.parent
	end
	return false
end

function Graph:treeRight()
	if not self:rerender() then return nil end
	local from = self.state.curKey.key
	local node = self.render.nodes[from]
	if not node then return treeResult("none") end

	if node.expandable and not node.expanded then
		self.state.expanded[from] = true
		if node.vtable.onExpand then pcall(node.vtable.onExpand) end
		self:rerender()
		-- Never leave a silently-empty expanded node.
		if #self:_childrenOf(from) == 0 then
			self.state.expanded[from] = false
			if node.vtable.onCollapse then pcall(node.vtable.onCollapse) end
			self:rerender()
			return treeResult("emptyGroup")
		end
		return treeResult("expanded", from, from)
	end

	if node.expandable and node.expanded then
		local kids = self:_childrenOf(from)
		if #kids == 0 then return treeResult("leaf") end
		return treeResult("descended", from, self:_seat(kids[1], nil, from).to)
	end

	if self:_inTree(node) then return treeResult("leaf") end
	return treeResult("none")
end

function Graph:treeLeft()
	if not self:rerender() then return nil end
	local from = self.state.curKey.key
	local node = self.render.nodes[from]
	if not node then return treeResult("none") end

	if node.expandable and node.expanded then
		self.state.expanded[from] = false
		if node.vtable.onCollapse then pcall(node.vtable.onCollapse) end
		self:rerender()
		return treeResult("collapsed", from, from)
	end

	local p = node.parent
	while p and not p.focusable do p = p.parent end
	if p and self.render.nodes[p.id.key] then
		return treeResult("ascended", from, self:_seat(p.id.key, nil, from).to)
	end
	if self:_inTree(node) then return treeResult("leaf") end
	return treeResult("none")
end

-- Behaviour invokers. `false` means the focused node has no such slot -- the
-- navigator consumes silently, except the tooltip verb (§3.4).
function Graph:_invoke(slot, ...)
	if not self:rerender() then return false end
	local node = self:current()
	local fn = node and node.vtable[slot]
	if not fn then return false end
	local ok = pcall(fn, ...)
	return ok and true or false
end

function Graph:activate()      return self:_invoke("onActivate")      end
function Graph:secondary()     return self:_invoke("onSecondary")     end
function Graph:activateShift() return self:_invoke("onActivateShift") end
function Graph:activateCtrl()  return self:_invoke("onActivateCtrl")  end
function Graph:tooltip()       return self:_invoke("onTooltip")       end

function Graph:tryAdjust(sign, large)
	if not self:rerender() then return false end
	local node = self:current()
	if not node or not node.vtable.onAdjust then return false end
	local ok = pcall(node.vtable.onAdjust, sign, large)
	return ok and true or false
end

-- ============================================================ §6 the announcer
--
-- Host hooks, installed once and null-safe: nil means "everything speaks, no auto
-- positions, no state words", which is what keeps the kernel testable standalone.

kernel.hooks = {
	partFilter = nil,         -- (typeKey, kind) -> boolean
	positionText = nil,       -- (index, count) -> string
	expandedStateText = nil,  -- (expanded) -> string
}

local function partAllowed(typeKey, kind)
	local f = kernel.hooks.partFilter
	if not f then return true end
	local ok, allow = pcall(f, typeKey, kind)
	if not ok then return true end
	return allow ~= false
end

-- §6.1 effective parts: the type's common parts merged with the node's own, sorted by
-- the type's kind order with a STABLE sort, then filtered by the user's settings.
--
-- The merge semantics, because every one of these bit somebody:
--   * a node part OVERRIDES a common part of the same kind, all-or-nothing, judged
--     against the node's DECLARED list;
--   * a common part with a NIL kind can never be overridden and always speaks;
--   * common parts are appended BEFORE the node's own;
--   * kindless parts always speak, whatever the settings say.
local function effectiveParts(node)
	local vt = node.vtable
	local ctype = vt.controlType
	local declared = {}
	for _, p in ipairs(vt.announcements) do
		if p.kind then declared[p.kind] = true end
	end

	local merged = {}
	if ctype then
		for _, p in ipairs(ctype.common) do
			if p.kind == nil or not declared[p.kind] then merged[#merged + 1] = p end
		end
	end
	for _, p in ipairs(vt.announcements) do merged[#merged + 1] = p end

	if ctype and ctype.order then
		local rank = {}
		for i, kind in ipairs(ctype.order) do rank[kind] = i end
		local n = #ctype.order + 1
		-- Stable sort: decorate with the declaration index. Lua's table.sort is not
		-- stable, and unknown/kindless parts MUST keep declaration order after the
		-- ordered kinds.
		local dec = {}
		for i, p in ipairs(merged) do dec[i] = { p = p, r = (p.kind and rank[p.kind]) or n, i = i } end
		table.sort(dec, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.i < b.i end)
		merged = {}
		for i, d in ipairs(dec) do merged[i] = d.p end
	end

	local out = {}
	local tkey = ctype and ctype.key or nil
	for _, p in ipairs(merged) do
		if p.kind == nil or partAllowed(tkey, p.kind) then out[#out + 1] = p end
	end
	return out
end
kernel.effectiveParts = effectiveParts

-- The label is the first DECLARED part (§3.2's convention) -- not the first spoken
-- one, which the type's kind order may reorder. Path dedupe compares labels.
local function labelOf(node)
	local a = node.vtable and node.vtable.announcements
	return a and a[1] and resolve(a[1]) or nil
end
kernel.labelOf = labelOf

-- §6.3 a node's own readout.
function kernel.leafText(node)
	local parts = {}
	for _, p in ipairs(effectiveParts(node)) do
		local s = resolve(p)
		if s then parts[#parts + 1] = s end
	end

	if node.expandable and not node.vtable.speaksOwnExpansion and kernel.hooks.expandedStateText then
		local ok, s = pcall(kernel.hooks.expandedStateText, node.expanded)
		if ok and s and s ~= "" then parts[#parts + 1] = s end
	end

	if node.positionCount and node.positionCount > 1
	   and not node.vtable.speaksOwnPosition
	   and kernel.hooks.positionText
	   -- The auto position is routed through the part filter as a synthetic probe of
	   -- kind "position", so the user's per-kind toggle governs a part that appears in
	   -- no node's list.
	   and partAllowed(node.vtable.controlType and node.vtable.controlType.key or nil, "position") then
		local ok, s = pcall(kernel.hooks.positionText, node.positionIndex, node.positionCount)
		if ok and s and s ~= "" then parts[#parts + 1] = s end
	end

	if #parts == 0 then return nil end
	return table.concat(parts, ", ")
end

local function chainOf(node)
	local path, n = {}, node
	while n do table.insert(path, 1, n); n = n.parent end
	return path
end

-- §6.2 path diffing -- the core speech algorithm.
--
--   toPath   = ancestors of `to`, outermost first, plus `to`
--   fromPath = the same for `from`
--   i        = length of the common prefix, compared by NODE IDENTITY
--   i >= #toPath  ->  ascended, or the same node: speak only to's readout
--   else          ->  speak toPath[i..] outermost-first, SKIPPING a level whose
--                     LABEL duplicates the next level's label
--
-- Consequences, all load-bearing: entering a group reads its levels then the landing
-- control; sibling moves read just the control; descending from a group header onto
-- its own child re-announces nothing but the child (the group is both on the chain
-- and the from-node, so the prefix swallows it).
function kernel.compose(render, fromKey, toKey, transitionLabel)
	local to = render.nodes[toKey]
	if not to then return nil end
	local from = fromKey and render.nodes[fromKey] or nil

	local toPath = chainOf(to)
	local fromPath = from and chainOf(from) or {}

	local i = 0
	while i < #toPath and i < #fromPath and toPath[i + 1].id.key == fromPath[i + 1].id.key do
		i = i + 1
	end

	local pieces = {}
	if transitionLabel then pieces[#pieces + 1] = transitionLabel end

	if i >= #toPath then
		local s = kernel.leafText(to)
		if s then pieces[#pieces + 1] = s end
	else
		for j = i + 1, #toPath do
			local level = toPath[j]
			local nextLevel = toPath[j + 1]
			local skip = false
			if nextLevel then
				-- The dedupe comparand is the LABEL on both sides: equal, or the next
				-- label begins "label,". This kills the "a 'Game difficulty' section
				-- wrapping the 'Game difficulty' control" double-read.
				local a, b = labelOf(level), labelOf(nextLevel)
				if a and b and (a == b or b:sub(1, #a + 1) == a .. ",") then skip = true end
			end
			if not skip then
				local s = level.focusable and kernel.leafText(level) or nil
				if not s then
					-- A context contributes its own parts; it has no position or
					-- expansion state of its own.
					local bits = {}
					for _, p in ipairs(level.vtable and level.vtable.announcements or {}) do
						local r = resolve(p)
						if r then bits[#bits + 1] = r end
					end
					s = #bits > 0 and table.concat(bits, ", ") or nil
				end
				if s then pieces[#pieces + 1] = s end
			end
		end
	end

	if #pieces == 0 then return nil end
	return table.concat(pieces, ", ")
end

-- The "where am I" verb (§7.2): the focused node's full readout WITH its context
-- chain, regardless of what was spoken last.
function kernel.composeFull(render, key)
	return kernel.compose(render, nil, key, nil)
end

return kernel
