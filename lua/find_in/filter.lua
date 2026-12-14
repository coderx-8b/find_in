local M = {}

-- Query matching is case-insensitive. Plain queries match exact substrings;
-- modifiers support prefix, suffix, or fuzzy matching.
local function prepare(query)
	local mode = "exact"
	if query:sub(1, 1) == "'" then
		mode, query = "exact", query:sub(2)
	elseif query:sub(1, 1) == "^" then
		mode, query = "prefix", query:sub(2)
	elseif query:sub(1, 1) == "*" then
		mode, query = "fuzzy", query:sub(2)
	end
	if query:sub(-1) == "$" and mode ~= "exact" then
		mode = mode == "prefix" and "both" or "suffix"
		query = query:sub(1, -2)
	end
	return mode, query:lower()
end

local function fuzzy(text, query)
	local positions, cursor = {}, 1
	for i = 1, #query do
		local found = text:find(query:sub(i, i), cursor, true)
		if not found then return nil end
		positions[#positions + 1] = found
		cursor = found + 1
	end
	return positions
end

-- Ranking only needs a score and start position. Avoid allocating a positions
-- array for every matching item; positions are built only for the highlighted
-- selection by `match_prepared`.
local function rank_prepared(value, mode, needle)
	if needle == "" then return 0, 0 end
	if mode == "exact" then
		local at = value:find(needle, 1, true)
		if at then return #needle, at end
	elseif mode == "prefix" or mode == "both" then
		if value:sub(1, #needle) == needle
			and (mode == "prefix" or value:sub(-#needle) == needle) then
			return #needle, 1
		end
	elseif mode == "suffix" then
		local at = #value - #needle + 1
		if at > 0 and value:sub(at) == needle then return #needle, at end
	else
		local first, cursor = nil, 1
		for i = 1, #needle do
			local found = value:find(needle:sub(i, i), cursor, true)
			if not found then return nil end
			first, cursor = first or found, found + 1
		end
		return cursor - first, first
	end
	return nil
end

function M.match(text, query)
	local mode, needle = prepare(query or "")
	local value = text:lower()
	return M.match_prepared(value, mode, needle)
end

-- `apply` tests many items against the same query. Prepare the query once and
-- lowercase each item once instead of repeating both operations per match.
function M.match_prepared(value, mode, needle)
	if needle == "" then return { score = 0, positions = {} } end
	if mode == "exact" then
		local at = value:find(needle, 1, true)
		if at then
			local positions = {}
			for i = at, at + #needle - 1 do positions[#positions + 1] = i end
			return { score = #needle, positions = positions }
		end
	elseif mode == "prefix" or mode == "both" then
		if value:sub(1, #needle) == needle then
			local positions = {}; for i = 1, #needle do positions[i] = i end
			if mode == "prefix" or value:sub(-#needle) == needle then return { score = #needle, positions = positions } end
		end
	elseif mode == "suffix" then
		local at = #value - #needle + 1
		if at > 0 and value:sub(at) == needle then
			local positions = {}; for i = at, #value do positions[#positions + 1] = i end
			return { score = #needle, positions = positions }
		end
	else
		local positions = fuzzy(value, needle)
		if positions then
			-- Prefer tighter matches, then matches that start earlier.
			return { score = positions[#positions] - positions[1] + 1, positions = positions }
		end
	end
	return nil
end

function M.apply(items, query, lowercase_cache)
	if not query or query == "" then return vim.deepcopy(items) end
	local mode, needle = prepare(query)
	local matches = {}
	for _, item in ipairs(items) do
		local value = lowercase_cache and lowercase_cache[item]
		if not value then
			value = item:lower()
			if lowercase_cache then lowercase_cache[item] = value end
		end
		local score, start = rank_prepared(value, mode, needle)
		if score then matches[#matches + 1] = { item = item, score = score, start = start } end
	end
	table.sort(matches, function(a, b)
		if a.score == b.score then
			if a.start == b.start then return a.item < b.item end
			return a.start < b.start
		end
		return a.score < b.score
	end)
	local out = {}; for _, entry in ipairs(matches) do out[#out + 1] = entry.item end
	return out
end

return M
