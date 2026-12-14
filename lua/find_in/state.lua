local path = require("find_in.path")
---@class FindInState
---@field process vim.SystemObj?
---@field scan_id integer
---@field cwd? { abs: string, rel: string }
---@field cached? { abs: string, rel: string }
---@field active? { abs: string, rel: string }
---@field paths { [integer]: { abs: string, rel: string } }
---@field init fun()
---@field set_active fun(dir: { abs: string, rel: string })
---@field cancel fun()
-- The methods and paths are populated below by module initialization.
---@diagnostic disable-next-line: missing-fields
---@type FindInState
local M = { process = nil, scan_id = 0 }
function M.init()
	local cwd = path.parse(vim.fn.getcwd())
	local cached = require("find_in.cache").read()
	M.cwd = cwd
	M.cached = cached and path.parse(cached.abs) or nil
	M.paths = {}
	for _, item in ipairs(require("find_in.cache").read_paths()) do
		local dir = path.parse(item.abs)
		if dir then
			M.paths[#M.paths + 1] = dir
		end
	end
	local initial = require("find_in.config").get().initial_dir
	M.active = type(initial) == "string" and initial ~= "cwd" and path.parse(initial)
		or (initial == "cached" and M.cached or cwd)
	if not M.active then
		M.active = cwd
	end
end
function M.set_active(dir)
	M.active = dir
end
function M.cancel()
	M.scan_id = M.scan_id + 1
	if M.process then
		pcall(function()
			M.process:kill(15)
		end)
		M.process = nil
	end
end
return M
