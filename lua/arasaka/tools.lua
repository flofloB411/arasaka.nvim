-- Tool check: which external programs exist and which are missing (with package names).
local M = {}

M.LIST = {
  { "fd", "fd", "File search (finder, explorer filter)" },
  { "rg", "ripgrep", "Text search in project" },
  { "fzf", "fzf", "Finder selection list" },
  { "bat", "bat", "Colored preview" },
  { "eza", "eza", "Folder preview" },
  { "git", "git", "Git status, branch, change signs" },
  { "lazygit", "lazygit", "Git UI (:Lazygit)" },
  { "delta", "git-delta", "Diff display in lazygit/git" },
  { "wl-copy", "wl-clipboard", "System clipboard (Wayland)" },
  { "gio", "glib2", "Trash in the explorer" },
  { "xdg-open", "xdg-utils", "Open externally (gx in explorer)" },
  { "zoxide", "zoxide", "Most visited folders" },
  { "g++", "gcc", "C/C++ compiler" },
  { "cmake", "cmake", "Build C/C++ projects" },
  { "ninja", "ninja", "fast build for CMake" },
  { "gdb", "gdb", "C/C++ debugger (F5)" },
  { "valgrind", "valgrind", "Memory check (:Valgrind)" },
  { "clang-tidy", "clang", "C/C++ lint (:Check)" },
  { "clangd", "clang", "Language server C/C++" },
  { "ipython", "ipython", "Python REPL (:Repl)" },
  { "pytest", "python-pytest", "Python tests (:Test)" },
  { "clang-format", "clang", "Formatter C/C++" },
  { "pyright-langserver", "pyright", "Language server Python" },
  { "ruff", "ruff", "Python: lint + format" },
  { "lua-language-server", "lua-language-server", "Language server Lua" },
  { "stylua", "stylua", "Formatter Lua" },
  { "bash-language-server", "bash-language-server", "Language server shell" },
  { "shellcheck", "shellcheck", "Shell lint (via bashls)" },
  { "shfmt", "shfmt", "Formatter shell" },
  { "rust-analyzer", "rust-analyzer", "Language server Rust" },
  { "taplo", "taplo-cli", "TOML: language server + format" },
  { "marksman", "marksman", "Language server Markdown" },
  { "yaml-language-server", "yaml-language-server", "Language server YAML" },
  { "dirfind", "own script", "Folder index (:Cd, projects), optional" },
}

-- { {bin, pkg, use, path|nil}, ... }, missing packages
function M.check()
  local rows, missing, seen = {}, {}, {}
  local dirfind = require("arasaka.config").path("dirfind")
  for _, t in ipairs(M.LIST) do
    -- show the personal extension only when it is set in setup()
    if t[1] == "dirfind" and not dirfind then goto continue end
    local bin = t[1] == "dirfind" and dirfind or t[1]
    local path = vim.fn.exepath(bin)
    if path == "" and vim.fn.executable(bin) == 1 then path = bin end
    rows[#rows + 1] = { bin = vim.fs.basename(t[1]), pkg = t[2], use = t[3], path = path ~= "" and path or nil }
    if path == "" and t[2] ~= "own script" and not seen[t[2]] then
      seen[t[2]] = true
      missing[#missing + 1] = t[2]
    end
    ::continue::
  end
  return rows, missing
end

-- detect the package manager; names are Arch names, translated for others (false = not in the archive)
M.MANAGERS = {
  { bin = "pacman", cmd = "sudo pacman -S --needed", map = {} },
  {
    bin = "apt",
    cmd = "sudo apt install",
    map = {
      fd = "fd-find",
      ["git-delta"] = "git-delta",
      glib2 = "libglib2.0-bin",
      gcc = "g++",
      ["python-pytest"] = "python3-pytest",
      ipython = "ipython3",
      clang = "clangd clang-format clang-tidy",
      ["lua-language-server"] = false,
      pyright = false,
      ["bash-language-server"] = false,
      stylua = false,
      ["taplo-cli"] = false,
      marksman = false,
      ["yaml-language-server"] = false,
      lazygit = false,
      ["rust-analyzer"] = false,
    },
  },
  {
    bin = "dnf",
    cmd = "sudo dnf install",
    map = {
      fd = "fd-find",
      ["git-delta"] = "git-delta",
      glib2 = "glib2",
      gcc = "gcc-c++",
      ["python-pytest"] = "python3-pytest",
      ipython = "python3-ipython",
      clang = "clang-tools-extra",
      ["lua-language-server"] = false,
      pyright = false,
      ["bash-language-server"] = false,
      stylua = false,
      ["taplo-cli"] = false,
      marksman = false,
      ["yaml-language-server"] = false,
    },
  },
  {
    bin = "brew",
    cmd = "brew install",
    map = {
      ["git-delta"] = "git-delta",
      glib2 = false,
      gcc = false,
      ["python-pytest"] = "pytest",
      clang = "llvm",
      ["wl-clipboard"] = false,
      ["xdg-utils"] = false,
      valgrind = false,
      ["taplo-cli"] = "taplo",
    },
  },
}

function M.manager()
  for _, m in ipairs(M.MANAGERS) do
    if vim.fn.executable(m.bin) == 1 then return m end
  end
end

-- command for the missing packages; second value: programs without a package (install yourself)
function M.install_cmd(missing, manager)
  if #missing == 0 then return nil end
  local m = manager or M.manager()
  if not m then return "Packages: " .. table.concat(missing, " "), {} end
  local names, manual, seen = {}, {}, {}
  for _, pkg in ipairs(missing) do
    local n = m.map[pkg]
    if n == nil then n = pkg end
    if n == false then
      manual[#manual + 1] = pkg
    elseif not seen[n] then
      seen[n] = true
      names[#names + 1] = n
    end
  end
  if #names == 0 then return nil, manual end
  return m.cmd .. " " .. table.concat(names, " "), manual
end

return M
