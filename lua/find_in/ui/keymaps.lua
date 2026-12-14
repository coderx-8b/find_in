local M = {}
local function each(keys, fn)
	if type(keys) == "string" then keys = { keys } end
	for _, key in ipairs(keys or {}) do fn(key) end
end

function M.attach(ctx)
	local maps = require("find_in.config").get().mappings
	local function redraw() require("find_in.ui.render").draw(ctx) end
	local function map(keys, fn)
		each(keys, function(key) vim.keymap.set("n", key, fn, { buffer = ctx.buf, silent = true, nowait = true, noremap = true }) end)
	end
	local function add_to_query(value)
		if ctx.show_help then return end
		ctx.query = ctx.query .. value
		ctx.filtered = require("find_in.filter").apply(ctx.files, ctx.query, ctx.lowercase_cache)
		ctx.selected = 1
		redraw()
	end
	local function refresh()
		if ctx.is_help_picker then
			ctx.filtered = require("find_in.filter").apply(ctx.files, ctx.query, ctx.lowercase_cache)
			ctx.selected = math.min(math.max(ctx.selected, 1), math.max(1, #ctx.filtered)); redraw()
			return
		end
		if ctx.is_buffer_picker then
			local labels, by_label, seen = {}, {}, {}
			for _, buf in ipairs(vim.api.nvim_list_bufs()) do
				if vim.api.nvim_buf_is_loaded(buf) and (vim.bo[buf].buflisted or vim.bo[buf].buftype == "help") then
					local name = vim.api.nvim_buf_get_name(buf)
					local label = name ~= "" and vim.fn.fnamemodify(name, ":~:.") or "[No Name]"
					if seen[label] then label = label .. "  (" .. buf .. ")" end
					seen[label], by_label[label] = true, buf; labels[#labels + 1] = label
				end
			end
			table.sort(labels, function(a, b) return a:lower() < b:lower() end)
			ctx.files, ctx.buffer_by_label, ctx.lowercase_cache = labels, by_label, {}
			ctx.filtered = require("find_in.filter").apply(labels, ctx.query, ctx.lowercase_cache)
			ctx.selected = math.min(math.max(ctx.selected, 1), math.max(1, #ctx.filtered)); redraw()
			return
		end
		local function update(files, targets)
			if not vim.api.nvim_win_is_valid(ctx.win) then return end
			ctx.files, ctx.file_targets, ctx.lowercase_cache = files, targets, {}
			ctx.filtered = require("find_in.filter").apply(files, ctx.query, ctx.lowercase_cache)
			ctx.selected = math.min(math.max(ctx.selected, 1), math.max(1, #ctx.filtered))
			redraw()
		end
		if not ctx.all_dirs then
			require("find_in.rg").scan(ctx.dir, function(files) update(files) end)
			return
		end
		local path = require("find_in.path")
		local st = require("find_in.state")
		local dirs, seen = {}, {}
		local function add_dir(dir)
			if dir and dir.abs and not seen[dir.abs] then
				seen[dir.abs] = true
				dirs[#dirs + 1] = dir
			end
		end
		add_dir(ctx.dir)
		add_dir(st.cwd)
		add_dir(st.cached)
		for _, item in ipairs(require("find_in.cache").read_paths()) do add_dir(path.parse(item.abs)) end
		local files, targets, seen_files = {}, {}, {}
		local uv = vim.uv
		local function scan_next(index)
			if index > #dirs then
				table.sort(files)
				update(files, targets)
				return
			end
			local dir = dirs[index]
			require("find_in.rg").scan(dir, function(entries)
				for _, entry in ipairs(entries) do
					local label = path.format(dir.abs) .. "/" .. entry
					local target = dir.abs .. "/" .. entry
					local identity = uv.fs_realpath(target) or target
					if not seen_files[identity] then
						seen_files[identity] = true
						files[#files + 1], targets[label] = label, target
					end
				end
				scan_next(index + 1)
			end)
		end
		scan_next(1)
	end
	local function change(dir)
		if not dir then return end
		-- These shortcuts should not rescan when their directory is already active.
		if ctx.dir and ctx.dir.abs == dir.abs then return end
		require("find_in.state").set_active(dir)
		-- Directory switching is also available from the buffers picker. Once
		-- one of those actions is used, turn the same window into a file picker.
		ctx.is_buffer_picker, ctx.buffer_by_label = false, nil
		ctx.dir, ctx.files, ctx.filtered, ctx.selected, ctx.query = dir, {}, {}, 1, ""
		ctx.lowercase_cache = {}
		redraw(); refresh()
	end
	local function close()
		if ctx.key_ns then vim.on_key(nil, ctx.key_ns); ctx.key_ns = nil end
		if vim.api.nvim_win_is_valid(ctx.win) then vim.api.nvim_win_close(ctx.win, true) end
	end
	local function move_help_cursor(delta)
		if not ctx.show_help then return false end
		if not vim.api.nvim_win_is_valid(ctx.win) then return true end
		local row = vim.api.nvim_win_get_cursor(ctx.win)[1]
		local line_count = vim.api.nvim_buf_line_count(ctx.buf)
		vim.api.nvim_win_set_cursor(ctx.win, { math.max(1, math.min(line_count, row + delta)), 0 })
		return true
	end
	local function open(kind)
		local file = ctx.filtered[ctx.selected]
		if not file then return end
		if ctx.is_buffer_picker then
			local target = ctx.buffer_by_label[file]
			if not target or not vim.api.nvim_buf_is_valid(target) then refresh(); return end
			close()
			if kind == "vsplit" then vim.cmd("vsplit") elseif kind == "split" then vim.cmd("split") elseif kind == "tab" then vim.cmd("tabnew") end
			vim.api.nvim_set_current_buf(target)
			return
		end
		if ctx.is_help_picker then
			local man_page = ctx.man_pages and ctx.man_pages[file]
			local api_topic = ctx.api_topics and ctx.api_topics[file]
			close()
			if kind == "vsplit" then vim.cmd("vsplit") elseif kind == "split" then vim.cmd("split") elseif kind == "tab" then vim.cmd("tabnew") end
			local source_win = vim.api.nvim_get_current_win()
			if man_page then
				vim.cmd.Man({ args = { man_page.section, man_page.name } })
			else
				vim.cmd.help({ bang = true, args = { api_topic or file } })
			end
			-- `:help!` still opens a new window. For the default action, remove
			-- the source window so the help topic replaces it like a file entry.
			if kind == "open" and source_win ~= vim.api.nvim_get_current_win()
				and vim.api.nvim_win_is_valid(source_win) then
				vim.api.nvim_win_close(source_win, true)
			end
			return
		end
		local target = ctx.file_targets and ctx.file_targets[file] or (ctx.dir.abs .. "/" .. file)
		close()
		if kind == "vsplit" then vim.cmd("vsplit") elseif kind == "split" then vim.cmd("split") elseif kind == "tab" then vim.cmd("tabnew") end
		vim.cmd.edit(vim.fn.fnameescape(target))
	end
	local function delete_selected()
		local file = ctx.filtered[ctx.selected]
		if not file then return end
		local target = ctx.file_targets and ctx.file_targets[file] or (ctx.dir.abs .. "/" .. file)
		if vim.fn.confirm("Delete " .. target .. "?", "&Delete\n&Cancel", 2) ~= 1 then return end
		if vim.fn.delete(target) ~= 0 then
			vim.notify("[find_in.nvim] Could not delete " .. target, vim.log.levels.ERROR)
			return
		end
		refresh()
	end
	-- Buffer-local nonrecursive mappings take printable keys before any global
	-- normal-mode mapping can consume them. Action mappings below replace these
	-- handlers for their configured keys.
	for byte = 32, 126 do
		local char = string.char(byte)
		map(char, function() add_to_query(char) end)
	end

	map(maps.close, close)
	-- In the filesystem picker this key switches to the cached directory.
	-- Standalone pickers have no directory to switch to, so make it a close key.
	if ctx.is_buffer_picker or ctx.is_help_picker then map(maps.switch_cached, close) end
	map(maps.help, function() ctx.show_help = not ctx.show_help; redraw() end)
	map("j", function() if not move_help_cursor(1) then add_to_query("j") end end)
	map("k", function() if not move_help_cursor(-1) then add_to_query("k") end end)
	map(maps.down, function() ctx.selected = math.min(#ctx.filtered, ctx.selected + 1); redraw() end)
	map(maps.up, function() ctx.selected = math.max(1, ctx.selected - 1); redraw() end)
	map(maps.open, function() open("open") end)
	map(maps.vsplit, function() open("vsplit") end)
	map(maps.split, function() open("split") end)
	map(maps.tab, function() open("tab") end)
	-- The cached-directory shortcut only applies to the filesystem picker.
	-- Help and buffer pickers are standalone lists and must stay in that mode
	-- when the same key is pressed.
	if not ctx.is_buffer_picker and not ctx.is_help_picker then
		map(maps.switch_cached, function()
			local st = require("find_in.state")
			if st.cached then change(st.cached) else vim.notify("[find_in.nvim] No cached directory", vim.log.levels.WARN) end
		end)
		map(maps.switch_cwd, function()
			local cwd = require("find_in.path").parse(vim.fn.getcwd())
			if cwd then
				require("find_in.state").cwd = cwd
				change(cwd)
			end
		end)
	end
	if not ctx.is_buffer_picker and not ctx.is_help_picker then
		map(maps.delete, delete_selected)
		map(maps.toggle_all_dirs, function()
			ctx.all_dirs = not ctx.all_dirs
			ctx.files, ctx.filtered, ctx.file_targets, ctx.selected = {}, {}, nil, 1
			ctx.lowercase_cache = {}
			redraw()
			refresh()
		end)
	end
	map(maps.refresh, refresh)
	map(maps.switch_path, function()
		if ctx.directory_dialog_win and vim.api.nvim_win_is_valid(ctx.directory_dialog_win) then
			vim.api.nvim_win_close(ctx.directory_dialog_win, true)
			ctx.directory_dialog_win, ctx.directory_dialog_buf = nil, nil
			return
		end
		ctx.directory_dialog_win, ctx.directory_dialog_buf = nil, nil
		local path = require("find_in.path")
		local st = require("find_in.state")
		local choices = {}
		for _, item in ipairs(require("find_in.cache").read_paths()) do
			local dir = path.parse(item.abs)
			if dir then choices[#choices + 1] = dir end
		end
		local add = { add_new = true }
		choices[#choices + 1] = add
		local footer = " Ctrl-N/P · Enter · Esc "
		local parent_width = vim.api.nvim_win_get_width(ctx.win)
		local parent_height = vim.api.nvim_win_get_height(ctx.win)
		local width = math.max(1, math.min(48, parent_width - 2))
		local height = math.max(1, math.min(10, parent_height - 2))
		local choice_buf, choice_win = require("find_in.ui.window").open({
			title = " Switch directory ", footer = footer,
			width = width, height = height, win = ctx.win,
			row = 0, col = math.max(0, parent_width - width - 2),
		})
		local selected = 1
		local function close_choices()
			if vim.api.nvim_win_is_valid(choice_win) then vim.api.nvim_win_close(choice_win, true) end
			ctx.directory_dialog_win, ctx.directory_dialog_buf = nil, nil
		end
		ctx.directory_dialog_win, ctx.directory_dialog_buf = choice_win, choice_buf
		local function draw_choices()
			if not vim.api.nvim_buf_is_valid(choice_buf) then return end
			local lines = {}
			for i, item in ipairs(choices) do
				local label = item.add_new and "+ Add directory…" or path.format(item.abs)
				lines[i] = (i == selected and "> " or "  ") .. label
			end
			vim.bo[choice_buf].modifiable = true
			vim.api.nvim_buf_set_lines(choice_buf, 0, -1, false, lines)
			vim.bo[choice_buf].modifiable = false
			if vim.api.nvim_win_is_valid(choice_win) then
				vim.api.nvim_win_set_cursor(choice_win, { selected, 0 })
			end
		end
		local function choose()
			-- The cursor can move independently of `selected` (for example via
			-- mouse clicks or native j/k navigation). Treat the visible row as
			-- the source of truth when Enter is pressed.
			if vim.api.nvim_win_is_valid(choice_win) then
				local row = vim.api.nvim_win_get_cursor(choice_win)[1]
				if row >= 1 and row <= #choices then selected = row end
			end
			local item = choices[selected]
			close_choices()
			local function apply(value)
				if not value or value == "" then return end
				local dir, err = path.parse(value)
				if not dir then vim.notify("[find_in.nvim] " .. err, vim.log.levels.ERROR); return end
				require("find_in.cache").add_path(dir)
				st.paths = { dir }
				for _, recent in ipairs(require("find_in.cache").read_paths()) do
					local parsed = path.parse(recent.abs)
					if parsed and parsed.abs ~= dir.abs then st.paths[#st.paths + 1] = parsed end
				end
				change(dir)
			end
			if not item then return end
			if item.add_new then
				vim.ui.input({ prompt = "Directory relative to ~: ", completion = "dir", default = "" }, apply)
			else
				st.cached = item
				require("find_in.cache").write(item)
				change(item)
			end
		end
		local function bind(keys, fn)
			for _, key in ipairs(keys) do
				vim.keymap.set("n", key, fn, { buffer = choice_buf, silent = true, nowait = true })
			end
		end
		bind({ "<C-n>", "<Down>" }, function() selected = math.min(#choices, selected + 1); draw_choices() end)
		bind({ "<C-p>", "<Up>" }, function() selected = math.max(1, selected - 1); draw_choices() end)
		bind({ "j" }, function() selected = math.min(#choices, selected + 1); draw_choices() end)
		bind({ "k" }, function() selected = math.max(1, selected - 1); draw_choices() end)
		bind({ "<CR>" }, choose)
		each(maps.switch_path, function(key) bind({ key }, close_choices) end)
		bind({ "q", "<Esc>" }, close_choices)
		draw_choices()
	end)

	-- Capture printable keys in normal mode so the picker remains a single
	-- window and filtering never edits/rebuilds the prompt as buffer text.
	ctx.key_ns = vim.api.nvim_create_namespace("find_in_input")
	local reserved = {}
	for _, value in pairs(maps) do
		each(value, function(key)
			local encoded = vim.api.nvim_replace_termcodes(key, true, true, true)
			reserved[vim.fn.keytrans(encoded)] = true
		end)
	end
	vim.on_key(function(key)
		if not vim.api.nvim_win_is_valid(ctx.win) or vim.api.nvim_get_current_win() ~= ctx.win then return end
		-- vim.ui.input() uses Neovim's command line in the default UI. The
		-- picker window remains current while that prompt is open, so checking
		-- only the current window would steal Backspace (and typed characters)
		-- from the input prompt.
		if vim.fn.mode():sub(1, 1) ~= "n" then return end
		if ctx.show_help then return end
		local trans = vim.fn.keytrans(key)
		if reserved[trans] then return end
		local changed = false
		if trans == "<BS>" or trans == "<C-h>" then
			if #ctx.query > 0 then ctx.query = vim.fn.strcharpart(ctx.query, 0, vim.fn.strchars(ctx.query) - 1); changed = true end
			if not changed then return "" end
		elseif trans == "<C-u>" then ctx.query, changed = "", true
		elseif key:byte() and key:byte() >= 128 and vim.fn.strchars(key) == 1 then
			ctx.query, changed = ctx.query .. key, true
		end
		if changed then
			ctx.filtered = require("find_in.filter").apply(ctx.files, ctx.query, ctx.lowercase_cache)
			ctx.selected = 1
			vim.schedule(redraw)
			return ""
		end
	end, ctx.key_ns)
	return refresh
end

return M
