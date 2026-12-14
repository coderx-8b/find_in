local M = {}
function M.size(value, maximum, minimum)
  local n = type(value) == "number" and value or 0.7
  if n > 0 and n <= 1 then n = math.floor(maximum * n) end
  return math.max(minimum, math.min(maximum, math.floor(n)))
end
function M.open(opts)
  opts = opts or {}
  local cfg, columns, lines = require("find_in.config").get().ui, vim.o.columns, vim.o.lines
  local width = opts.width or M.size(cfg.width, columns - 4, 40)
  local height = opts.height or M.size(cfg.height, lines - 6, 10)
  local row = opts.row or math.max(0, lines - height - 2)
  local col = opts.col or 1
  local buf = vim.api.nvim_create_buf(false, true)
  local win = vim.api.nvim_open_win(buf, true, { relative = opts.win and "win" or "editor", win = opts.win, style = "minimal", width = width, height = height,
    row = row, col = col, border = cfg.border,
    title = opts.title or " > ", title_pos = "left", footer = opts.footer or "  0 | 0 / 0 ", footer_pos = "right" })
  vim.bo[buf].buftype = "nofile"; vim.bo[buf].bufhidden = "wipe"; vim.bo[buf].swapfile = false
  vim.wo[win].cursorline = true; vim.wo[win].wrap = false; vim.wo[win].signcolumn = "no"
  -- Keep the real editor cursor from obscuring the `>` selection marker.
  -- Neovim can render the terminal cursor through either Cursor or
  -- TermCursor depending on the UI. Hide both in this window.
  vim.wo[win].winhighlight = "Cursor:Normal,CursorIM:Normal,TermCursor:Normal"
  return buf, win
end
return M
