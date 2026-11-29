-- New project from a template: C++ (CMake), C (Make), Python (pyproject + venv + pytest).
-- Only creates in a new or empty folder, never overwrites anything.
local U = require("arasaka.util")
local M = {}

local CPP = {
  ["CMakeLists.txt"] = [[
cmake_minimum_required(VERSION 3.20)
project(%NAME% LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

add_compile_options(-Wall -Wextra -Wpedantic)

add_executable(%NAME% src/main.cpp)

enable_testing()
add_executable(%NAME%_test tests/test_main.cpp)
add_test(NAME %NAME%_test COMMAND %NAME%_test)
]],
  ["src/main.cpp"] = [[
#include <iostream>
#include <string>

int main(int argc, char* argv[]) {
    std::string name = argc > 1 ? argv[1] : "Arasaka";
    std::cout << "Hello, " << name << "!\n";
    return 0;
}
]],
  ["tests/test_main.cpp"] = [[
#include <cassert>

int add(int a, int b) { return a + b; }

int main() {
    assert(add(2, 3) == 5);
    return 0;
}
]],
  [".clang-format"] = "BasedOnStyle: LLVM\nIndentWidth: 4\nColumnLimit: 100\n",
  [".gitignore"] = "build/\ncompile_commands.json\n.cache/\n",
  ["README.md"] = "# %NAME%\n\n| Command | Action |\n|---|---|\n| :Build | build |\n| :Run | run |\n| :Test | tests (ctest) |\n| F5 | debug (gdb) |\n",
}

local C = {
  ["Makefile"] = [[
CC      ?= gcc
CFLAGS  ?= -std=c17 -Wall -Wextra -Wpedantic -g
TARGET  := %NAME%
SRC     := $(wildcard src/*.c)

$(TARGET): $(SRC)
	$(CC) $(CFLAGS) -o $@ $^ -lm

run: $(TARGET)
	./$(TARGET)

clean:
	rm -f $(TARGET)

.PHONY: run clean
]],
  ["src/main.c"] = [[
#include <stdio.h>

int main(void) {
    printf("Hello, Arasaka!\n");
    return 0;
}
]],
  [".clang-format"] = "BasedOnStyle: LLVM\nIndentWidth: 4\nColumnLimit: 100\n",
  [".gitignore"] = "%NAME%\n*.o\n",
}

local PY = {
  ["pyproject.toml"] = [[
[project]
name = "%NAME%"
version = "0.1.0"
requires-python = ">=3.11"

[tool.ruff]
line-length = 100

[tool.ruff.lint]
select = ["E", "F", "W", "I", "B", "UP"]

[tool.pytest.ini_options]
pythonpath = ["src"]
testpaths = ["tests"]
]],
  ["src/%PKG%/__init__.py"] = "",
  ["src/%PKG%/__main__.py"] = [[
def greet(name: str) -> str:
    return f"Hello, {name}!"


def main() -> None:
    print(greet("Arasaka"))


if __name__ == "__main__":
    main()
]],
  ["tests/test_greet.py"] = [[
from %PKG%.__main__ import greet


def test_greet() -> None:
    assert greet("World") == "Hello, World!"
]],
  [".gitignore"] = ".venv/\n__pycache__/\n.pytest_cache/\n.ruff_cache/\n",
}

M.KINDS = {
  { "cpp", "C++ (CMake, ctest)", CPP, "src/main.cpp" },
  { "c", "C (Make)", C, "src/main.c" },
  { "python", "Python (pyproject, venv, pytest, ruff)", PY, "src/%PKG%/__main__.py" },
}

local function fill(s, name)
  local pkg = name:lower():gsub("[^%w_]", "_")
  return (s:gsub("%%NAME%%", name):gsub("%%PKG%%", pkg))
end

-- returns the main file or nil, error
function M.create(kind, dir)
  local def
  for _, k in ipairs(M.KINDS) do
    if k[1] == kind then def = k end
  end
  if not def then return nil, "unknown template" end
  dir = vim.fn.fnamemodify(vim.fn.expand(dir), ":p"):gsub("/$", "")
  local name = vim.fs.basename(dir)
  if not name:match("^[%w_%-%.]+$") then return nil, "Folder name: only letters, digits, _ - ." end
  if U.is_dir(dir) and next(vim.fn.readdir(dir)) then return nil, "Folder is not empty: " .. U.short(dir) end
  if kind == "python" then
    -- the package name must not shadow an existing module (e.g. "py", "test", "json")
    local pkg = name:lower():gsub("[^%w_]", "_")
    local r = vim
      .system({
        "python3",
        "-c",
        "import importlib.util,sys; sys.exit(0 if importlib.util.find_spec(sys.argv[1]) else 1)",
        pkg,
      }, { text = true })
      :wait(5000)
    if r.code == 0 then
      return nil,
        ("Package name '%s' clashes with an existing Python module – choose another folder name"):format(pkg)
    end
  end
  local files = {}
  for rel, content in pairs(def[3]) do
    files[fill(rel, name)] = fill(content, name)
  end
  for rel in pairs(files) do
    if U.exists(dir .. "/" .. rel) then return nil, "already exists: " .. rel end
  end
  for rel, content in pairs(files) do
    local ok, err = U.write_file(dir .. "/" .. rel, content)
    if not ok then return nil, err end
  end
  if vim.fn.executable("git") == 1 then vim.system({ "git", "init", "-q", dir }):wait(5000) end
  return dir .. "/" .. fill(def[4], name)
end

-- venv with system packages (pytest/ipython come from the system, no network needed)
function M.make_venv(dir, cb)
  vim.system(
    { "python3", "-m", "venv", "--system-site-packages", dir .. "/.venv" },
    { text = true, timeout = 60000 },
    function(r)
      vim.schedule(function()
        if r.code == 0 then
          U.info("venv created: " .. U.short(dir) .. "/.venv")
        else
          U.err("venv: " .. vim.trim(r.stderr or ""))
        end
        if cb then cb(r.code == 0) end
      end)
    end
  )
end

function M.new()
  U.select(M.KINDS, { prompt = "New project", format_item = function(k) return k[2] end }, function(k)
    if not k then return end
    U.input(
      { prompt = "Folder (new or empty): ", default = U.short(vim.fn.getcwd()) .. "/", completion = "dir" },
      function(d)
        if not d or d == "" then return end
        local main, err = M.create(k[1], d)
        if not main then return U.err("New project: " .. err) end
        local root = vim.fn.fnamemodify(vim.fn.expand(d), ":p"):gsub("/$", "")
        require("arasaka.cd").go(root)
        vim.cmd("edit " .. vim.fn.fnameescape(main))
        require("arasaka.explorer").open({ path = root, mode = "side", focus = false })
        U.info("Project created: " .. U.short(root) .. "\n:Build  //  :Run  //  :Test")
        if k[1] == "python" then M.make_venv(root) end
        if k[1] == "cpp" then require("arasaka.build").configure() end
      end
    )
  end)
end

return M
