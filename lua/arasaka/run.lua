-- Run or build the current file in the floating terminal (the window stays with the exit code).
local U = require("arasaka.util")
local M = {}

local function find_up(path, names)
  local f = vim.fs.find(names, { path = vim.fs.dirname(path), upward = true, limit = 1 })[1]
  return f and vim.fs.dirname(f) or nil
end

local function outbin()
  local rt = vim.env.XDG_RUNTIME_DIR
  return ((rt and rt ~= "") and rt or vim.fn.stdpath("run")) .. "/arasaka-run"
end

-- command (list) + working folder per file type
function M.command(path, ft)
  local dir = vim.fs.dirname(path)
  if ft == "python" then
    local root = find_up(path, { ".venv" })
    local py = root and (root .. "/.venv/bin/python") or "python3"
    return { py, path }, dir
  elseif ft == "sh" or ft == "bash" then
    return { "bash", path }, dir
  elseif ft == "zsh" then
    return { "zsh", path }, dir
  elseif ft == "lua" then
    return { "nvim", "-l", path }, dir
  elseif ft == "c" or ft == "cpp" then
    local mk = find_up(path, { "Makefile", "makefile" })
    if mk then return { "make", "-C", mk }, mk end
    local cm = find_up(path, { "CMakeLists.txt" })
    if cm and U.is_dir(cm .. "/build") then return { "cmake", "--build", cm .. "/build" }, cm end
    local cc = ft == "c" and { "gcc", "-std=c17" } or { "g++", "-std=c++20" }
    local bin = outbin()
    local build = table.concat(
      vim.tbl_map(vim.fn.shellescape, vim.list_extend(cc, { "-Wall", "-Wextra", "-g", path, "-o", bin })),
      " "
    )
    return { "sh", "-c", build .. " && " .. vim.fn.shellescape(bin) }, dir
  elseif ft == "rust" then
    local root = find_up(path, { "Cargo.toml" })
    if root then return { "cargo", "run" }, root end
  elseif ft == "javascript" then
    return { "node", path }, dir
  end
  return nil
end

-- simple single-file runner; :Run uses build.run (project detection)
function M.run_simple()
  local buf = vim.api.nvim_get_current_buf()
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" or vim.bo[buf].buftype ~= "" then return U.warn("Run: not a file") end
  local cmd, cwd = M.command(path, vim.bo[buf].filetype)
  if not cmd then return U.warn("Run: nothing set up for '" .. vim.bo[buf].filetype .. "'") end
  if vim.bo[buf].modified then vim.cmd("silent write") end
  require("arasaka.term").open(
    cmd,
    { title = "RUN // " .. vim.fs.basename(path), cwd = cwd, keep = true, width = 0.8, height = 0.7 }
  )
end

function M.run() return require("arasaka.build").run() end

return M
