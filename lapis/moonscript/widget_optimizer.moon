
-- a MoonScript compatible transformer that can optimize a MoonScript
-- class-based Lapis widget's rendering code. Use with moonc --transform
--
-- optimizations include:
-- * rendering static HTML into string fragments, supports interleaving chunks of HTML and dynamic content
-- * flattening function callbacks passed to element builders into the top-level scope to avoid unnecessary allocation of functions and stack pushes with function calls.
-- * merging adjacent HTML string fragments into single writes
-- * stripping the use of the buffer's function environment scope where possible so that the functions are not dependent on a function environment when rendering
--   * The conversion from the scope's builder function to a buffer call is only done for approved list of tags, listed below
-- * marking widget methods that have no dependency on the function environment using a sentinel function environment
--   * Marked functions do not need the function lock since no state needs to be preserved across yields, so they can take a fast path when being called
--
-- what gets rewritten:
-- * only instance methods of the classes in the file, along with the control flow and callbacks nested in them. Every class in the file is assumed to be a widget or a mixin for one
-- * anything the transformer doesn't understand is left as a regular builder call
--
-- examples:
-- * `a class: "title", href: url, name` writes the static string `<a class="title"`, then the href attribute at runtime, then name escaped
-- * `div class: "a", -> span "b"` writes `<div class="a"><span>b</span></div>` as a single string, no function is created
-- * `td value` checks the type of value at runtime since it could be a table of attributes. A table goes to the regular builder, anything else is written as content
-- * `element "table", ...` with a literal name is treated like a tag with that name
-- * `widget Thing!` and other calls left for the builder are called on the buffer directly, `@_buffer\render_widget Thing!`, without looking up the name in the buffer's scope
-- * plain global references that aren't immediately called have their expressions rewritte, `strong` -> `@_buffer.scope.strong`

-- output differences for optimized widgets:
-- * attributes are written in source order, instead of the default hash table order
-- * optimized code depends on `@_buffer`, so a valid self must be available in all methods when rendering
-- * a callback written in an optimized method always writes to the self's buffer, even if it's passed to a different buffer
-- * marked methods and the functions created inside of them all share the global sentinel function environment, not a unique per-render object, so it should not be edited
--
-- configuration:
-- * any global function call is optimized into a tag, unless the name is a Lua global, `ngx`, `jit`, `bit`, or `html_5`. This is the same rule the buffer's scope uses at runtime, but the transformer can't see what globals exist when the widget renders, so other names have to be listed
-- * globals: names of your own global functions. They are called as they are, and read as regular globals
-- * skip: names of builders that are added to the buffer's `builders` table at runtime. They are called with `@_buffer\build "name", ...`, which makes a regular tag when there is no builder with that name. `html_5` is always called this way
--
--     require("lapis.moonscript.widget_optimizer").configure globals: {"format_date"}, skip: {"js_if"}

import escape, RESERVED_NAMES from require "lapis.html"

compile = require "moonscript.compile"

loadstring = loadstring or load
unpack = unpack or table.unpack

-- must match the list in lapis.html
VOID_TAGS = {name, true for name in *{
  "area", "base", "br", "col", "command", "embed", "hr", "img", "input",
  "keygen", "link", "meta", "param", "source", "track", "wbr"
}}

-- globals that aren't the name of a tag, and that a method can't read and
-- still be called without the scope of the buffer: the ones Lua has for
-- environments and loading code, and the name of the parent method
OTHER_GLOBALS = {name, true for name in *{
  "getfenv", "setfenv", "load", "loadstring", "loadfile", "dofile", "module"
  "newproxy", "gcinfo", "rawlen"

  "super"
}}

-- names that are called through the builders of the buffer
BUILDERS = { html_5: true }

INVALID_ATTRIBUTE_NAME = "[%s%c\"'>/=]"

-- temporaries are locals of the block they are emitted in
MAX_TEMPS = 100

-- Lua allows 200 locals in scope at once in a function. Temporaries are only
-- added while the estimate for the function stays under this
MAX_FUNCTION_LOCALS = 150

-- blocks are only moved into a function that has this much room left
MIN_INLINE_BUDGET = 40

-- LuaJIT can't jump over more than 32768 instructions, so a loop or
-- conditional can't hold more code than that. Lowered code has more
-- instructions than the builder call it replaces, and a block that is moved
-- adds its code to the function around it. Functions with more syntax nodes
-- than this are left alone
MAX_FUNCTION_NODES = 7500

-- a call that tests the type of its first argument has more instructions for
-- its size than anything else that is lowered, so a function only gets this
-- many of them
MAX_FUNCTION_GUARDS = 300

-- these are parsed as names
KEYWORD_VALUES = { true: true, false: true, nil: true }

-- a method that reads no other global is called without the scope of the
-- buffer for an environment. These are the names that the scope of a buffer
-- never makes an element for, except the ones in OTHER_GLOBALS
KNOWN_GLOBALS = {name, true for name in pairs RESERVED_NAMES when not OTHER_GLOBALS[name]}

-- when origin is passed, each copied name and function is stored in it with
-- the node it is a copy of
copy_tree = (node, origin) ->
  return node unless type(node) == "table"
  out = setmetatable {k, copy_tree(v, origin) for k, v in pairs node}, getmetatable node
  if origin and (node[1] == "ref" or node[1] == "fndef")
    origin[out] = node
  out

local inlinable

-- how many syntax nodes are in a function, counting the blocks that would be
-- moved into it when with_blocks is set
function_size = do
  count = (node, with_blocks) ->
    return 0 unless type(node) == "table"

    if node[1] == "fndef" and (node[4] == "slim" or node[4] == "fat")
      return 1 unless with_blocks and inlinable node

    -- a class compiles to far more code than its node count suggests
    size = node[1] == "class" and 40 or 1
    for k, v in pairs node
      if type(k) == "number" and k > 0
        size += if type(v) == "string" and k > 1
          1
        else
          count v, with_blocks
    size

  (fn, with_blocks) ->
    count fn[5], with_blocks

-- an upper estimate of how many locals are in scope at once in the compiled
-- function, counting the hidden ones MoonScript adds for loops,
-- comprehensions and the like. is_tag_call is passed when blocks given to tag
-- calls will be moved into the function
estimate_locals = do
  count_refs = (node) ->
    return 0 unless type(node) == "table"
    return 1 if node[1] == "ref"

    count = 0
    for k, v in pairs node
      if type(k) == "number" and k > 0
        count += count_refs v
    count

  count_tables = (node) ->
    return 0 unless type(node) == "table"

    count = node[1] == "table" and 1 or 0
    for k, v in pairs node
      if type(k) == "number" and k > 0
        count += count_tables v
    count

  -- statements that don't have a value. Any other statement is an expression,
  -- which is stored in a hidden local unless it's a call
  STATEMENTS = {name, true for name in *{
    "assign", "update", "import", "local", "export", "declare",
    "declare_with_shadows", "return", "break", "continue", "class", "comment"
  }}

  walk = (node) ->
    return 0 unless type(node) == "table"

    a, b, c = node[2], node[3], node[4]
    count = 0

    switch node[1]
      when "fndef"
        -- locals of a nested function are its own
        if type(a) == "table" and (c == "slim" or c == "fat")
          return 0
      when "assign"
        if type(a) == "table" and type(b) == "table"
          -- a destructuring assignment stores its value in a hidden local
          count += count_refs(a) + count_tables a
      when "import", "local", "declare_with_shadows", "declare"
        if type(a) == "table"
          count += #a + 1
      when "for"
        if type(a) == "string" and type(b) == "table"
          count += 5
      when "foreach"
        if type(a) == "table" and type(b) == "table"
          count += count_refs(a) + count_tables(a) + #a + 8
      when "with", "switch", "comprehension", "tblcomprehension", "class", "if", "unless"
        count += 3

    for k, v in pairs node
      if type(k) == "number" and k > 0
        count += walk v

    count

  local peak

  -- the locals a statement adds to the scope it is in, and the most that are
  -- in scope at once inside of it
  statement = (stm, is_tag_call) ->
    return 0, 0 unless type(stm) == "table"

    switch stm[1]
      when "if", "unless"
        own = walk stm[2]
        inner = peak stm[3], is_tag_call
        for i=4,#stm
          clause = stm[i]
          continue unless type(clause) == "table"
          switch clause[1]
            when "elseif"
              own += walk clause[2]
              inner = math.max inner, peak clause[3], is_tag_call
            when "else"
              inner = math.max inner, peak clause[2], is_tag_call
            else
              own += walk clause
        own, inner
      when "for"
        0, 5 + walk(stm[3]) + peak stm[4], is_tag_call
      when "foreach"
        names = stm[2]
        count = type(names) == "table" and count_refs(names) + count_tables(names) + #names or 0
        -- the list that is looped over and its bounds stay in scope after
        -- the loop
        3, count + 5 + walk(stm[3]) + peak stm[4], is_tag_call
      when "while"
        walk(stm[2]), peak stm[3], is_tag_call
      when "with"
        0, 3 + walk(stm[2]) + peak stm[3], is_tag_call
      when "do"
        0, peak stm[2], is_tag_call
      when "switch"
        own = 3 + walk stm[2]
        inner = 0
        if type(stm[3]) == "table"
          for clause in *stm[3]
            continue unless type(clause) == "table"
            switch clause[1]
              when "case"
                own += walk clause[2]
                inner = math.max inner, peak clause[3], is_tag_call
              when "else"
                inner = math.max inner, peak clause[2], is_tag_call
              else
                own += walk clause
        own, inner
      when "decorated"
        own, inner = statement stm[2], is_tag_call
        own + 3 + walk(stm[3]), inner
      when "chain"
        if is_tag_call and is_tag_call stm
          own, inner = 0, 0
          for arg in *stm[3][2]
            if inlinable arg
              inner = math.max inner, peak arg[5], is_tag_call
            else
              own += walk arg
          own, inner
        elseif type(stm[#stm]) == "table" and stm[#stm][1] == "call"
          walk(stm), 0
        else
          1 + walk(stm), 0
      else
        if STATEMENTS[stm[1]]
          walk(stm), 0
        else
          1 + walk(stm), 0

  peak = (stms, is_tag_call) ->
    return walk(stms) unless type(stms) == "table" and type(stms[1]) != "string"

    declared, most = 0, 0
    for stm in *stms
      own, inner = statement stm, is_tag_call
      most = math.max most, declared + own + inner
      declared += own

    most

  (fn, is_tag_call) ->
    #fn[2] + 1 + peak fn[5], is_tag_call

is_node = (node, kind) ->
  type(node) == "table" and node[1] == kind

-- Compiles a copy of the tree with a scope that looks every name up as it's
-- compiled. The callback gets the ref node from the tree, true if it's a
-- local where it's read, and the function nodes from the tree that it's
-- inside of. A ref that the callback doesn't get was never compiled as a
-- name. Returns false for a tree that doesn't compile or that has an export
-- statement, the names it declares are globals.
scan_names = (tree, callback) ->
  origin = {}
  probe = copy_tree tree, origin
  exports = false
  functions = {}
  -- for a scope, the names that it has declared that can't be read yet
  undeclared = {}

  class NameBlock extends compile.RootBlock
    new: (...) =>
      super ...
      compilers = @value_compilers
      @value_compilers = setmetatable {
        ref: (block, node) ->
          if ref = origin[node]
            name = node[2]
            scope = block
            found = false
            while scope
              hidden = undeclared[scope]
              if scope._names[name] != nil and not (hidden and hidden[name])
                found = true
                break
              scope = scope.parent

            callback ref, found, functions

          compilers.ref block, node

        fndef: (block, node, ...) ->
          table.insert functions, origin[node] or false
          out = compilers.fndef block, node, ...
          table.remove functions
          out
      }, __index: compilers

      statements = @statement_compilers
      @statement_compilers = setmetatable {
        export: (...) ->
          exports = true
          statements.export ...

        -- `a = a` compiles to `local a = a` when every name is new and no
        -- value is a function, the values are evaluated before the names
        -- are in scope
        assign: (block, node, ...) ->
          names, values = node[2], node[3]
          fresh = {}
          for name in *names
            real_name = if type(name) == "string"
              name
            elseif is_node name, "ref"
              name[2]

            if real_name
              if block\has_name real_name, true
                fresh = nil
                break
              fresh[real_name] = true
            elseif not is_node name, "temp_name"
              fresh = nil
              break

          if fresh
            for value in *values
              if is_node value, "fndef"
                fresh = nil
                break

          before = undeclared[block]
          undeclared[block] = fresh if fresh
          out = statements.assign block, node, ...
          undeclared[block] = before
          out
      }, __index: statements

    block: (...) =>
      with child = super ...
        .block = @block
        .value_compilers = @value_compilers
        .statement_compilers = @statement_compilers

  ok, code = pcall compile.tree, probe, scope: NameBlock
  ok and code and not exports

-- a table from the ref nodes of the tree to "local" or "global"
resolve_names = (tree) ->
  names = {}
  ok = scan_names tree, (ref, is_local) ->
    if is_local
      names[ref] = "local"
    elseif names[ref] == nil
      names[ref] = "global"

  ok and names

-- a table from the function nodes of the tree to the globals that are read
-- inside of each one
global_reads = (tree) ->
  reads = {}
  ok = scan_names tree, (ref, is_local, functions) ->
    return if is_local or ref[2] == "super" or KEYWORD_VALUES[ref[2]]
    for fn in *functions
      if fn
        reads[fn] or= {}
        reads[fn][ref[2]] = true

  ok and reads

-- every name referenced anywhere in the tree, temporaries must avoid these
collect_used_names = do
  walk = (node, names) ->
    return unless type(node) == "table"
    if node[1] == "ref" and type(node[2]) == "string"
      names[node[2]] = true

    for k, v in pairs node
      if type(k) == "number" and k > 0
        if type(v) == "string"
          names[v] = true
        else
          walk v, names

  (tree) ->
    names = {}
    walk tree, names
    names

-- the Lua value of a string literal that has no interpolation
string_literal_value = (node) ->
  return nil unless is_node(node, "string") and #node == 3 and type(node[3]) == "string"

  code = compile.tree { {"return", {"string", node[2], node[3]}} }
  return nil unless code

  fn = loadstring code
  return nil unless fn

  success, value = pcall fn
  if success and type(value) == "string"
    value

-- only plain integers, other number formats are left for the runtime
integer_literal_value = (node) ->
  return nil unless is_node(node, "number") and type(node[2]) == "string"
  digits = node[2]
  return nil unless digits\match "^%d+$"
  if digits == "0" or (not digits\match("^0") and #digits <= 9)
    digits

literal_value = (node) ->
  string_literal_value(node) or integer_literal_value(node)

string_node = (value, pos) ->
  encoded = value\gsub "[%c\\\"]", (char) ->
    switch char
      when "\\" then "\\\\"
      when '"' then '\\"'
      when "\n" then "\\n"
      when "\r" then "\\r"
      when "\t" then "\\t"
      else string.format "\\%03d", char\byte!

  {"string", '"', encoded, [-1]: pos}

-- the method of the buffer behind each name that its scope provides
BUFFER_METHODS = {
  text: "write_escaped"
  raw: "write"
  widget: "render_widget"
  render: "render"
  capture: "capture"
  element: "element"
}

-- statements that keep the names they declare to themselves. `for x in *y`
-- and `switch` are left out, they are compiled with a local in front of them
SCOPED_STATEMENTS = {name, true for name in *{
  "chain", "if", "unless", "for", "while", "do"
}}

-- if a list of statements may declare a name, so it needs a scope of its own
declares = (stms) ->
  for stm in *stms
    -- `a if b` declares what the statement in front does
    if is_node(stm, "decorated") and (is_node(stm[3], "if") or is_node(stm[3], "unless"))
      stm = stm[2]

    return true unless type(stm) == "table" and SCOPED_STATEMENTS[stm[1]]

    -- a chain that isn't a call is assigned to a local to evaluate it
    return true if stm[1] == "chain" and not is_node stm[#stm], "call"

  false

-- an expression that can't run other code when it is evaluated. Field
-- access, operators and string interpolation can all run metamethods
is_pure = (node) ->
  switch type(node) == "table" and node[1]
    when "ref", "number", "fndef"
      true
    when "string"
      #node == 3 and type(node[3]) == "string"
    else
      false

-- an expression that can never be false or nil
is_truthy = (node) ->
  is_node(node, "string") or is_node(node, "fndef") or is_node(node, "number")

-- an expression whose value can't be changed by evaluating another one
is_constant = (node) ->
  is_pure(node) and not is_node node, "ref"

-- can produce more than one value as the last argument of a call. Calls and
-- varargs can, and so can expressions like `if` that compile to a function
-- call. Anything not known to have a single value is treated as if it could
is_multi = (node) ->
  switch type(node) == "table" and node[1]
    when "ref", "self", "number", "string", "fndef", "table", "exp", "parens", "not", "minus", "length", "comprehension", "tblcomprehension"
      false
    when "chain"
      is_node node[#node], "call"
    else
      true

is_block = (node) ->
  is_node(node, "fndef") and node[4] == "slim" and #node[2] == 0

-- a block whose body does the same thing when it runs in the function around
-- it. A return would leave that function, varargs would be the ones of that
-- function, an export would apply to the rest of it, and a break or continue
-- outside of a loop of the block would act on a loop around the tag
inlinable = do
  leaves_scope = (node, in_loop) ->
    return false unless type(node) == "table"

    switch node[1]
      when "return", "export"
        return true
      when "break", "continue"
        return true unless in_loop
      when "for", "foreach", "while"
        in_loop = true
      when "fndef"
        return false

    is_string = node[1] == "string"

    for k, v in pairs node
      continue unless type(k) == "number" and k > 0
      if type(v) == "table"
        return true if leaves_scope v, in_loop
      elseif v == "..." and not is_string
        return true

    false

  (node) ->
    return false unless is_block node
    return false unless type(node[3]) == "table" and #node[3] == 0
    return false unless type(node[5]) == "table"

    for stm in *node[5]
      return false if leaves_scope stm

    true

-- A builder call is converted into a list of operations:
--
--   {"static", string}               html written as is
--   {"eval", name, node}             store an expression in a temporary
--   {"hold", name, extra, node}      store every value of an expression
--   {"attr", name, node}             write an attribute with a runtime value
--   {"escaped", nodes, guard, extra} pass nodes to write_escaped
--   {"raw", nodes, guard, extra}     pass nodes to write
--   {"block", statements}            run the body of a block
--
-- With guard the operation only runs if the first node is truthy. The builder
-- stops writing at the first false or nil argument that follows another.
--
-- The builder evaluates every argument before it writes anything. To keep
-- that order, an argument is stored in a temporary when evaluating it could
-- run other code, or when a later argument could change what it evaluates to.
class Lowering
  new: (@names, @skip, @builders, @real_globals, @used_names, @allow_inline=true, @allow_guards=true) =>
    @temp_count = 0
    @lowered_count = 0
    @temp_budget = 0
    @inline = false
    @inlined_count = 0
    @rewritten_count = 0
    @guard_budget = 0

    @type_name = "_wo_type"
    while @used_names[@type_name]
      @type_name ..= "_"

  -- lower the body of a function, limiting temporaries to what fits.
  -- buffer_name is the local that holds the buffer, a block shares the one
  -- of the method it's in
  function_body: (fn, buffer_name=@buffer_name) =>
    outer_budget, outer_inline, outer_buffer = @temp_budget, @inline, @buffer_name
    outer_guards = @guard_budget
    @buffer_name = buffer_name
    @guard_budget = @allow_guards and MAX_FUNCTION_GUARDS or 0

    -- one local is the buffer
    budget = MAX_FUNCTION_LOCALS - 1 - estimate_locals fn, (stm) -> @tag_name(stm) != nil
    @inline = @allow_inline and budget >= MIN_INLINE_BUDGET and function_size(fn, true) <= MAX_FUNCTION_NODES

    unless @inline
      budget = MAX_FUNCTION_LOCALS - 1 - estimate_locals fn

    @temp_budget = math.min MAX_TEMPS, budget

    -- nothing is lowered without a budget
    if function_size(fn) > MAX_FUNCTION_NODES
      @temp_budget = 0
    fn[5] = @statements fn[5]
    @temp_budget, @inline, @buffer_name = outer_budget, outer_inline, outer_buffer
    @guard_budget = outer_guards

  temp_name: =>
    while true
      @temp_count += 1
      name = "_wo_#{@temp_count}"
      return name unless @used_names[name]

  -- only a name that is known to be a global is one that the builder provides
  global_name: (ref) =>
    @names[ref] == "global" and not @skip[ref[2]]

  -- the scope of a buffer makes an element for any global that isn't one
  -- of its own functions
  element_name: (name) =>
    not BUFFER_METHODS[name] and name\match("^%a[%w_]*$") != nil

  tag_name: (node) =>
    return nil unless is_node(node, "chain") and #node == 3
    ref, call = node[2], node[3]
    return nil unless is_node(ref, "ref") and is_node(call, "call")
    name = ref[2]
    return nil unless @global_name ref

    if name == "element"
      -- `element "table", ...` is the same call as a tag with that name
      args = call[2]
      tag = type(args) == "table" and string_literal_value args[1]
      return nil unless tag and tag\match("^%a[%w:_-]*$") and tag != "text" and tag != "raw"
      return tag, [args[i] for i=2,#args], true

    if name == "text" or name == "raw" or @element_name name
      name, call[2]

  -- slots are {container, key, force} for each runtime argument in the order
  -- the builder evaluates them
  hoist: (ops, slots, pos) =>
    last_call = 0
    first_attr = nil
    for i, slot in ipairs slots
      node = slot[1][slot[2]]
      -- reading a global can run a metamethod
      is_global = is_node(node, "ref") and @names[node] != "local" and not KEYWORD_VALUES[node[2]]
      if is_global or not is_pure node
        last_call = i

      if slot[1][1] == "attr"
        first_attr or= i

    for i, {container, key, force} in ipairs slots
      node = container[key]
      -- writing an attribute can run a __tostring metamethod, so nothing is
      -- read after the first one is written
      after_attr = first_attr and i > first_attr
      continue unless force or i <= last_call or after_attr

      name = @temp_name!

      if force == "hold"
        extra = @temp_name!
        table.insert ops, {"hold", name, extra, node}
        container.extra = {"ref", extra, [-1]: pos}
      else
        table.insert ops, {"eval", name, node}

      container[key] = {"ref", name, [-1]: pos}

  attributes: (tbl) =>
    seen = {}
    out = {}

    for item in *tbl[2]
      return nil unless type(item) == "table" and #item == 2
      key_node, value_node = item[1], item[2]

      key = if is_node key_node, "key_literal"
        key_node[2]
      else
        string_literal_value key_node

      return nil unless type(key) == "string"
      return nil if key == "" or key\match(INVALID_ATTRIBUTE_NAME) or key\match "^__"
      return nil if seen[key]
      seen[key] = true

      if value = literal_value value_node
        table.insert out, {"static", " #{key}=\"#{escape value}\""}
      else
        table.insert out, {"attr", key, value_node}

    out

  lower_call: (node) =>
    name, args = @tag_name node
    return nil unless name

    pos = node[-1]
    is_element = name != "text" and name != "raw"

    ops = {}
    writes = {}
    slots = {}
    has_attributes = false
    dynamic_first = false

    if is_element
      table.insert writes, {"static", "<#{name}"}

      first = args[1]
      if is_node first, "table"
        attrs = @attributes first
        return nil unless attrs

        for op in *attrs
          if op[1] == "attr"
            table.insert slots, {op, 3}
          table.insert writes, op

        has_attributes = true
      elseif first != nil and not is_truthy first
        -- a first argument of unknown type could be a table of attributes,
        -- so its type is tested when it runs
        return nil if VOID_TAGS[name] or @guard_budget <= 0

        for arg in *args
          return nil if is_node arg, "fndef"

        dynamic_first = true

    contents = [args[i] for i=(has_attributes and 2 or 1),#args]

    for arg in *contents
      return nil if is_node arg, "table"

    void = is_element and VOID_TAGS[name]

    -- blocks are moved into the function when no content has to be
    -- evaluated before they run
    values = [literal_value(arg) or false for arg in *contents]

    inline = @inline and is_element and not void
    if inline
      inline = false
      for i, arg in ipairs contents
        if inlinable arg
          inline = true
        elseif not values[i]
          inline = false
          break

    if void and #contents == 0
      table.insert writes, {"static", "/>"}
    elseif void
      -- how the tag closes depends on the runtime type of the content
      for arg in *contents
        return nil unless string_literal_value arg

      table.insert writes, {"static", ">"}
    elseif is_element
      table.insert writes, {"static", ">"}

    for i, arg in ipairs contents
      if value = values[i]
        table.insert writes, {"static", name == "raw" and value or escape value}
        continue

      if inline
        table.insert writes, {"block", arg[5]}
        continue

      rest = [contents[k] for k=i,#contents]
      guard = (i > 1 or has_attributes) and not is_truthy rest[1]
      nodes = {unpack rest}

      for k, node in ipairs rest
        continue if is_constant node

        force = if k == #rest and is_multi node
          -- every value of the last argument is passed on by the builder
          return nil if #rest > 1
          -- nothing has been written yet, so it can be evaluated in place
          continue unless next writes
          "hold"
        elseif k == 1 and (guard or dynamic_first)
          -- evaluated once, then tested and written. A name is read once
          -- too, since reading a global can run a metamethod
          true

        table.insert slots, {nodes, k, force}

      table.insert writes, {name == "raw" and "raw" or "escaped", nodes, guard}
      break

    if is_element and not (void and #contents == 0)
      table.insert writes, {"static", "</#{name}>"}

    return nil unless next writes

    @hoist ops, slots, pos

    -- one more local is used for the buffer
    return nil if @count_temps(ops) + 1 > @temp_budget

    target = ops
    if dynamic_first
      target = {}
      @guard_budget -= 1

    local content
    for op in *writes
      if nodes = (op[1] == "escaped" or op[1] == "raw") and op[2]
        op[4] = nodes.extra
        nodes.extra = nil
        content or= op

      table.insert target, op

    if dynamic_first
      table.insert ops, {"guard", name, content[2], target, content[4]}
      @uses_type = true

    @lowered_count += 1
    ops

  emit: (ops, pos) =>
    merge = (ops) ->
      merged = {}
      for op in *ops
        last = merged[#merged]
        if op[1] == "static" and last and last[1] == "static"
          last[2] ..= op[2]
        elseif op[1] == "guard"
          table.insert merged, {"guard", op[2], op[3], merge(op[4]), op[5], op[6]}
        else
          table.insert merged, {unpack op}

      merged

    merged = merge ops

    buffer = {"ref", @buffer_name, [-1]: pos}
    @uses_buffer = true

    call = (method, args) ->
      {
        "chain"
        buffer
        {"colon", method}
        {"call", args}
        [-1]: pos
      }

    out = {}

    local emit_ops
    emit_ops = (merged, out) ->
      for op in *merged
        if op[1] == "block" and not declares op[2]
          for stm in *op[2]
            table.insert out, stm
          continue

        table.insert out, switch op[1]
          when "guard"
            {_, name, nodes, inner, extra} = op

            -- a table is a set of attributes, which the regular builder handles
            builder = if extra
              call "_element_held", { string_node(name, pos), copy_tree(nodes[1]), copy_tree(extra) }
            else
              args = [copy_tree(node) for node in *nodes]
              table.insert args, 1, string_node(name, pos)
              call "element", args

            is_table = {
              "exp"
              {"chain", {"ref", @type_name, [-1]: pos}, {"call", { copy_tree nodes[1] }}, [-1]: pos}
              "=="
              string_node "table", pos
              [-1]: pos
            }

            {"if", is_table, {builder}, {"else", emit_ops(inner, {})}, [-1]: pos}
          when "static"
            call "write", { string_node op[2], pos }
          when "eval"
            {"assign", {{"ref", op[2], [-1]: pos}}, {op[3]}, [-1]: pos}
          when "hold"
            {"assign", {{"ref", op[2], [-1]: pos}, {"ref", op[3], [-1]: pos}}, {call "_hold", {op[4]}}, [-1]: pos}
          when "attr"
            call "attr", { string_node(op[2], pos), op[3] }
          when "block"
            {"do", op[2], [-1]: pos}
          when "escaped", "raw"
            write = if op[4]
              call op[1] == "raw" and "_write_held" or "_write_escaped_held", { op[2][1], op[4] }
            else
              call op[1] == "raw" and "write" or "write_escaped", op[2]

            if op[3]
              {"if", op[2][1], {write}, [-1]: pos}
            else
              write

      out

    emit_ops merged, out

    if #out == 1 and not declares out
      out[1]
    else
      {"do", out, [-1]: pos}

  count_temps: (ops) =>
    count = 0
    for op in *ops
      switch op[1]
        when "eval"
          count += 1
        when "hold"
          count += 2
    count

  -- lower the bodies of blocks that were passed as tag content. used is how
  -- many temporaries are in scope around the operations
  blocks: (ops, used=0) =>
    temps = @count_temps ops
    out = {}

    for op in *ops
      switch op[1]
        when "block"
          -- the body runs with the temporaries before it still in scope
          outer_budget = @temp_budget
          @temp_budget -= used + temps

          body, before, after = @statements op[2], true
          @temp_budget = outer_budget
          @inlined_count += 1

          -- static html at the edges of the body is written with the tags
          -- around it
          table.insert out, {"static", before} if before
          if next body
            op[2] = body
            table.insert out, op
          table.insert out, {"static", after} if after
          continue
        when "eval"
          if is_block op[3]
            @function_body op[3]
        when "escaped", "raw"
          for node in *op[2]
            if is_block node
              @function_body node

      table.insert out, op

    for i=#ops,1,-1
      ops[i] = nil

    for i, op in ipairs out
      ops[i] = op

  -- neighbouring builder calls are joined so their static html is written
  -- together
  -- with edges, static html written at the start and at the end of the
  -- statements is returned as strings instead
  statements: (stms, edges) =>
    return stms unless type(stms) == "table"

    out = {}
    local pending, pending_pos, before, after, at_start

    static_edge = (from_end) ->
      first, last = 1, #pending
      if from_end
        first = last + 1
        while first > 1 and pending[first - 1][1] == "static"
          first -= 1
      else
        last = 0
        while pending[last + 1] and pending[last + 1][1] == "static"
          last += 1

      return nil if first > last

      edge = table.concat [pending[i][2] for i=first,last]
      pending = [op for i, op in ipairs pending when i < first or i > last]
      edge

    flush = (last) ->
      if pending
        if edges
          unless at_start == false or next out
            before = static_edge!
          after = static_edge true if last

        at_start = false

        if next pending
          node = @emit pending, pending_pos
          if node[1] == "do" and not declares node[2]
            for stm in *node[2]
              table.insert out, stm
          else
            table.insert out, node
        pending = nil

    for stm in *stms
      ops = @lower_call stm

      unless ops
        flush!
        table.insert out, @statement stm
        continue

      if pending and @count_temps(pending) + @count_temps(ops) + 1 > @temp_budget
        flush!

      @blocks ops, pending and @count_temps(pending) or 0

      if pending
        for op in *ops
          table.insert pending, op
      else
        pending = ops
        pending_pos = stm[-1]

    flush true
    out, before, after

  -- a statement that wasn't lowered may contain statement lists that can be
  statement: (stm) =>
    return stm unless type(stm) == "table"

    switch stm[1]
      when "if", "unless"
        stm[3] = @statements stm[3]
        for i=4,#stm
          clause = stm[i]
          if is_node clause, "elseif"
            clause[3] = @statements clause[3]
          elseif is_node clause, "else"
            clause[2] = @statements clause[2]
      when "for", "foreach"
        stm[4] = @statements stm[4]
      when "while", "with"
        stm[3] = @statements stm[3]
      when "do"
        stm[2] = @statements stm[2]
      when "switch"
        if type(stm[3]) == "table"
          for clause in *stm[3]
            if is_node clause, "case"
              clause[3] = @statements clause[3]
            elseif is_node clause, "else"
              clause[2] = @statements clause[2]
      when "decorated"
        if ops = @lower_call stm[2]
          @blocks ops
          stm[2] = @emit ops, stm[2][-1]
      when "chain"
        if @tag_name stm
          for arg in *stm[3][2]
            if is_block arg
              @function_body arg

    stm

  -- calls that are left for the builder are made on the buffer, and any
  -- other global that isn't a real one is read from the scope of the buffer,
  -- so the names don't have to be found through the environment of the
  -- function
  builder_calls: (fn, buffer) =>
    scope_name = (node) ->
      is_node(node, "ref") and @names[node] == "global" and not @real_globals[node[2]]

    local walk

    -- a name is replaced in the node that holds it
    visit = (node, key) ->
      child = node[key]
      if scope_name child
        pos = child[-1]
        node[key] = {"chain", {"ref", buffer, [-1]: pos}, {"dot", "scope"}, {"dot", child[2]}, [-1]: pos}
        @rewritten_count += 1
        @uses_buffer = true
      else
        walk child

    -- a name that is assigned isn't read
    targets = (names) ->
      for name in *names
        walk name if is_node name, "chain"

    walk = (node) ->
      return unless type(node) == "table"

      switch node[1]
        when "class"
          return
        when "declare", "declare_with_shadows", "local", "export"
          -- a list of names
          return
        when "fndef"
          -- self is another object in there
          return if node[4] == "fat"
          if type(node[2]) == "table"
            for arg in *node[2]
              visit arg, 2 if type(arg) == "table"
          walk node[5]
          return
        when "assign"
          if type(node[2]) == "table"
            targets node[2]
            walk node[3]
            return
        when "update"
          targets {node[2]}
          visit node, 4
          return
        when "foreach"
          walk node[3]
          walk node[4]
          return
        when "import"
          visit node, 3
          return
        when "chain"
          ref, call = node[2], node[3]
          if scope_name ref
            name = ref[2]
            pos = node[-1]

            method = if is_node(call, "call") and type(call[2]) == "table"
              if @builders[name]
                "build"
              elseif not @skip[name]
                BUFFER_METHODS[name] or @element_name(name) and "element"

            node[2] = {"ref", buffer, [-1]: pos}
            if method
              unless BUFFER_METHODS[name]
                table.insert call[2], 1, string_node(name, pos)
              table.insert node, 3, {"colon", method}
            else
              table.insert node, 3, {"dot", "scope"}
              table.insert node, 4, {"dot", name}

            @rewritten_count += 1
            @uses_buffer = true

      for k, v in pairs node
        visit node, k if type(k) == "number" and k > 0

    -- default arguments are evaluated before the local exists
    walk fn[5]

  class_body: (body) =>
    return unless type(body) == "table"

    for item in *body
      continue unless is_node item, "props"
      for i=2,#item
        pair = item[i]
        continue unless type(pair) == "table"
        key, value = pair[1], pair[2]
        -- only instance methods, where self is the widget
        continue unless is_node key, "key_literal"
        continue unless is_node(value, "fndef") and value[4] == "fat"
        continue unless type(value[5]) == "table"

        -- the buffer is read once into a local that everything in the
        -- method shares, like the functions inside of it share the scope
        buffer = @temp_name!
        @uses_buffer = false
        @function_body value, buffer
        @builder_calls value, buffer

        if @uses_buffer
          pos = value[-1]
          table.insert value[5], 1, {"assign", {{"ref", buffer, [-1]: pos}}, {{"self", "_buffer", [-1]: pos}}, [-1]: pos}

-- wraps the methods that read no global other than the known ones with the
-- _mark_direct function of lapis.html, returns how many
direct_methods = (tree, used_names, opts) ->
  reads = global_reads tree
  return 0 unless reads

  known = KNOWN_GLOBALS
  if opts and opts.globals
    known = setmetatable {name, true for name in *opts.globals}, __index: KNOWN_GLOBALS

  direct_name = "_wo_direct"
  while used_names[direct_name]
    direct_name ..= "_"

  count = 0
  for stm in *tree
    continue unless is_node stm, "class"
    continue unless type(stm[4]) == "table"

    for item in *stm[4]
      continue unless is_node item, "props"
      for i=2,#item
        pair = item[i]
        continue unless type(pair) == "table"
        key, value = pair[1], pair[2]
        -- the constructor has to stay a function for the class
        continue unless is_node(key, "key_literal") and key[2] != "new"
        continue unless is_node(value, "fndef") and value[4] == "fat"

        globals = reads[value] or {}
        qualifies = true
        for name in pairs globals
          unless known[name]
            qualifies = false
            break

        continue unless qualifies
        pos = value[-1]
        pair[2] = {"chain", {"ref", direct_name, [-1]: pos}, {"call", {value}}, [-1]: pos}
        count += 1

  if count > 0
    table.insert tree, 1, {
      "assign"
      {{"ref", direct_name}}
      {{"chain", {"ref", "require"}, {"call", {string_node "lapis.html", 0}}, {"dot", "_mark_direct"}, [-1]: 0}}
      [-1]: 0
    }

  count

lower_tree = (tree, names, opts, allow_inline, allow_guards) ->
  real_globals = {name, true for name in pairs OTHER_GLOBALS}
  for name in pairs KNOWN_GLOBALS
    real_globals[name] = true

  for name in pairs KEYWORD_VALUES
    real_globals[name] = true

  if opts and opts.globals
    for name in *opts.globals
      real_globals[name] = true

  builders = {name, true for name in pairs BUILDERS when not real_globals[name]}
  if opts and opts.skip
    for name in *opts.skip
      builders[name] = true unless real_globals[name] or BUFFER_METHODS[name]

  skip = {name, true for name in pairs real_globals}
  for name in pairs builders
    skip[name] = true

  if opts and opts.skip
    for name in *opts.skip
      skip[name] = true

  used_names = collect_used_names tree
  lowering = Lowering names, skip, builders, real_globals, used_names, allow_inline, allow_guards

  for stm in *tree
    if is_node stm, "class"
      lowering\class_body stm[4]

  if lowering.uses_type
    table.insert tree, 1, {"assign", {{"ref", lowering.type_name}}, {{"ref", "type"}}, [-1]: 0}

  direct_count = direct_methods tree, used_names, opts

  tree, lowering.lowered_count, lowering.inlined_count, lowering.rewritten_count, direct_count

-- compiles the tree to check that Lua accepts the result, a function can go
-- over one of Lua's limits when code is added to it
loads = (tree) ->
  ok, code = pcall compile.tree, copy_tree tree
  return false unless ok and code
  loadstring(code) != nil

-- The locals a function will have are only estimated, so the result is
-- checked. If it doesn't load the tree is lowered again without moving blocks
-- into their methods, then also without the type tests that use an upvalue,
-- and if that doesn't load it's returned as it was
optimize = (tree, opts) ->
  names = resolve_names tree
  return tree, 0, 0, 0, 0 unless names

  if opts and opts.verify == false
    return lower_tree tree, names, opts, true, true

  for {allow_inline, allow_guards} in *{{true, true}, {false, true}, {false, false}}
    origin = {}
    copy = copy_tree tree, origin
    out, lowered, inlined, rewritten, direct = lower_tree copy, {ref, names[source] for ref, source in pairs origin}, opts, allow_inline, allow_guards
    return tree, 0, 0, 0, 0 if lowered == 0 and rewritten == 0 and direct == 0
    return out, lowered, inlined, rewritten, direct if loads out

  tree, 0, 0, 0, 0

-- the module is the transform. `configure` returns a transform with options:
--   skip: names of builders that the buffer has when the widget renders.
--     They are called with the build method of the buffer
--   globals: names of globals that aren't tags. A method can read them and
--     still be called without the scope of the buffer
--   verify: set to false to skip checking that the result loads
setmetatable {
  configure: (opts) ->
    (tree) -> optimize tree, opts
}, {
  __call: (tree) => optimize tree
}
