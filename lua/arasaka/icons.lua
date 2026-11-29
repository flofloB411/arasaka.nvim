-- Icon table (Nerd Font v3). Only code points; glyphs are made with nr2char (see util.icon).
local U = require("arasaka.util")
local M = {}

local cp = {
  -- interface
  folder = 0xf07b,
  folder_open = 0xf07c,
  folder_link = 0xf482,
  file_link = 0xf481,
  file = 0xf15b,
  search = 0xf002,
  history = 0xf1da,
  text = 0xf0f6,
  tree = 0xf0e8,
  briefcase = 0xf0b1,
  new = 0xf0fe,
  cog = 0xf013,
  wrench = 0xf0ad,
  check = 0xf0f1,
  power = 0xf011,
  git = 0xe702,
  branch = 0xe0a0,
  fork = 0xf126,
  session = 0xf0e2,
  buffers = 0xf0c5,
  database = 0xf1c0,
  clock = 0xf017,
  vim = 0xe62b,
  lock = 0xf023,
  terminal = 0xf489,
  bolt = 0xf0e7,
  warn = 0xf071,
  keyboard = 0xf11c,
  home = 0xf015,
}

-- file type -> { code point, highlight }
local ext = {
  lua = { 0xe620, "ArasakaTreeIcLua" },
  py = { 0xe606, "ArasakaTreeIcPy" },
  pyi = { 0xe606, "ArasakaTreeIcPy" },
  c = { 0xe61e, "ArasakaTreeIcC" },
  h = { 0xe61e, "ArasakaTreeIcC" },
  cpp = { 0xe61d, "ArasakaTreeIcC" },
  cc = { 0xe61d, "ArasakaTreeIcC" },
  cxx = { 0xe61d, "ArasakaTreeIcC" },
  hpp = { 0xe61d, "ArasakaTreeIcC" },
  hh = { 0xe61d, "ArasakaTreeIcC" },
  sh = { 0xf489, "ArasakaTreeIcSh" },
  bash = { 0xf489, "ArasakaTreeIcSh" },
  zsh = { 0xf489, "ArasakaTreeIcSh" },
  md = { 0xf48a, "ArasakaTreeIcDoc" },
  markdown = { 0xf48a, "ArasakaTreeIcDoc" },
  txt = { 0xf0f6, "ArasakaTreeIcDoc" },
  json = { 0xe60b, "ArasakaTreeIcConf" },
  toml = { 0xe615, "ArasakaTreeIcConf" },
  yaml = { 0xe615, "ArasakaTreeIcConf" },
  yml = { 0xe615, "ArasakaTreeIcConf" },
  ini = { 0xe615, "ArasakaTreeIcConf" },
  conf = { 0xe615, "ArasakaTreeIcConf" },
  rs = { 0xe7a8, "ArasakaTreeIcRust" },
  js = { 0xe60c, "ArasakaTreeIcJs" },
  ts = { 0xe628, "ArasakaTreeIcJs" },
  html = { 0xe60e, "ArasakaTreeIcJs" },
  css = { 0xe614, "ArasakaTreeIcJs" },
  vim = { 0xe62b, "ArasakaTreeIcLua" },
  png = { 0xf1c5, "ArasakaTreeIcMedia" },
  jpg = { 0xf1c5, "ArasakaTreeIcMedia" },
  jpeg = { 0xf1c5, "ArasakaTreeIcMedia" },
  gif = { 0xf1c5, "ArasakaTreeIcMedia" },
  svg = { 0xf1c5, "ArasakaTreeIcMedia" },
  webp = { 0xf1c5, "ArasakaTreeIcMedia" },
  pdf = { 0xf1c1, "ArasakaTreeIcMedia" },
  mp4 = { 0xf1c8, "ArasakaTreeIcMedia" },
  mkv = { 0xf1c8, "ArasakaTreeIcMedia" },
  mp3 = { 0xf1c7, "ArasakaTreeIcMedia" },
  flac = { 0xf1c7, "ArasakaTreeIcMedia" },
  zip = { 0xf1c6, "ArasakaTreeIcMedia" },
  gz = { 0xf1c6, "ArasakaTreeIcMedia" },
  xz = { 0xf1c6, "ArasakaTreeIcMedia" },
  zst = { 0xf1c6, "ArasakaTreeIcMedia" },
  tar = { 0xf1c6, "ArasakaTreeIcMedia" },
  lock = { 0xf023, "ArasakaTreeIcConf" },
  log = { 0xf0f6, "ArasakaTreeHidden" },
}

local names = {
  [".gitignore"] = { 0xe702, "ArasakaTreeIcGit" },
  [".gitmodules"] = { 0xe702, "ArasakaTreeIcGit" },
  [".gitattributes"] = { 0xe702, "ArasakaTreeIcGit" },
  Makefile = { 0xf085, "ArasakaTreeIcConf" },
  ["CMakeLists.txt"] = { 0xf085, "ArasakaTreeIcConf" },
  ["Cargo.toml"] = { 0xe7a8, "ArasakaTreeIcRust" },
  ["init.lua"] = { 0xe62b, "ArasakaTreeIcLua" },
  [".zshrc"] = { 0xf489, "ArasakaTreeIcSh" },
  [".bashrc"] = { 0xf489, "ArasakaTreeIcSh" },
  ["README.md"] = { 0xf48a, "ArasakaTreeIcReadme" },
  LICENSE = { 0xf0f6, "ArasakaTreeIcReadme" },
}

function M.get(name) return U.icon(cp[name]) end

-- icon + highlight for a file name
function M.file(name)
  local hit = names[name]
  if not hit then
    local e = name:match("%.([^.]+)$")
    hit = e and ext[e:lower()]
  end
  if hit then return U.icon(hit[1]), hit[2] end
  return U.icon(cp.file), "ArasakaTreeIcFile"
end

-- icon for a file type (when only the filetype is known)
function M.dir(open, link)
  if link then return U.icon(cp.folder_link) end
  return U.icon(open and cp.folder_open or cp.folder)
end

M.cp = cp
return M
