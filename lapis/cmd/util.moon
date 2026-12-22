
import insert, concat from table
import escape_pattern from require "lapis.util"

split = (str, delim using escape_pattern) ->
  str ..= delim
  [part for part in str\gmatch "(.-)" .. escape_pattern delim]

-- wrap test based on tokens
wrap_text = (text, indent=0, max_width=80) ->
  width = max_width - indent
  words = split text, " "
  pos = 1
  lines = {}
  while pos <= #words
    line_len = 0
    line = {}
    while true
      word = words[pos]
      break if word == nil
      error "can't wrap text, words too long" if #word > width
      break if line_len + #word > width

      pos += 1
      insert line, word
      line_len += #word + 1 -- +1 for the space

    insert lines, concat line, " "

  concat lines, "\n" .. (" ")\rep indent

-- This function is no longer used in Lapis since switch to argparse, but many
-- random command line tools I have written happen to depend on this so it
-- stays, sorry!
columnize = (rows, indent=2, padding=4, wrap=true) ->
  max = 0
  max = math.max max, #row[1] for row in *rows

  left_width = indent + padding + max

  formatted = for row in *rows
    padd = (max - #row[1]) + padding
    concat {
      (" ")\rep indent
      row[1]
      (" ")\rep padd
      wrap and wrap_text(row[2], left_width) or row[2]
    }

  concat formatted, "\n"

get_free_port = ->
  socket = require "socket"

  sock = socket.bind "*", 0
  _, port = sock\getsockname!
  sock\close!

  port

default_environment = do
  _inner = ->
    io.stderr\write "WARNING: You called `default_environment` from the module `lapis.cmd.util`. This function has been moved to `lapis.environment`\n\n"
    _inner = require("lapis.environment").default_environment
    _inner!

  -> _inner!

parse_flags = (input) ->
  flags = {}

  filtered = for arg in *input
    if flag = arg\match "^%-%-?(.+)$"
      k,v = flag\match "(.-)=(.*)"
      if k
        flags[k] = v
      else
        flags[flag] = true
      continue
    arg

  flags, filtered

package_searchpath = package.searchpath or (name, path) ->
  sep = package.config\sub 1, 1
  name = name\gsub "%.", sep
  errors = {}
  for template in path\gmatch "[^;]+"
    filepath = template\gsub "%?", name
    f = io.open filepath, "r"
    if f
      f\close!
      return filepath
    table.insert errors, "no file '#{filepath}'"

  nil, table.concat errors, "\n"

-- Replace the current process with a shell command, so that signals and the exit
-- status go directly to and from the command. Uses LuaJIT's ffi or luaposix.
-- Only returns if the process could not be replaced: nil and an error message.
-- Writes a warning if replacing the process is supported but failed
replace_process = (cmd) ->
  import running_in_test from require "lapis.spec"
  return nil, "can't replace process in test suite" if running_in_test!
  return nil, "process replacement disabled by LAPIS_NO_EXEC" if os.getenv("LAPIS_NO_EXEC") == "1"

  -- the same shell that os.execute uses
  shell = "/bin/sh"
  -- exec makes the shell replace itself with the command
  shell_args = { "-c", "exec #{cmd}" }

  -- buffered output is lost when the process is replaced
  io.stdout\flush!
  io.stderr\flush!

  errors = {}

  if jit
    has_ffi, ffi = pcall require, "ffi"
    if has_ffi
      _, err = pcall ->
        ffi.cdef "int execvp(const char *file, char *const argv[]);"
        -- LuaJIT keeps the first declaration of a function, and other code may have
        -- declared it with different argument types
        execvp = ffi.cast "int (*)(const char *, char *const *)", ffi.C.execvp
        -- the extra element is the NULL terminator
        argv = ffi.new "const char *[4]", { shell, shell_args[1], shell_args[2] }
        execvp shell, ffi.cast "char *const *", argv
        "execvp failed with errno #{ffi.errno!}"

      insert errors, "ffi: #{err}"

  has_posix, unistd = pcall require, "posix.unistd"
  if has_posix
    _, err = unistd.execp shell, shell_args
    insert errors, "luaposix: #{err}"

  unless next errors
    return nil, "LuaJIT or luaposix is required to replace process"

  err = concat errors, ", "
  io.stderr\write "WARNING: Failed to replace the lapis process, using a child process instead. Signals sent to lapis will not reach it (#{err})\n"
  nil, err

{ :replace_process, :columnize, :split, :get_free_port, :default_environment, :parse_flags, :package_searchpath }
