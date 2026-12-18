
-- Syntax tree transform that lowers html builder calls in widget methods into
-- direct buffer writes. Use with: moonc --transform
--
-- `a class: "title", href: url, name` becomes a write of the precomputed
-- string `<a class="title"`, a runtime attribute write for href, and an
-- escaped write of name.
--
-- Only statements inside instance methods of classes that have a parent are
-- rewritten, along with the control flow and tag blocks nested in them.
-- Anything that isn't understood is left for the regular builder.
--
-- Differences from the regular builder:
--
-- * Attributes are written in source order, the regular builder writes them
--   in hash table order.
-- * Lowered code writes to `@_buffer`, so a lowered method must be called
--   with the widget that is currently rendering as self. Calling it with
--   another widget instance as self is an error.
-- * The regular builder calls a global function if one exists with the name
--   of the tag. The transform only knows about names in the file it is
--   compiling. Use `configure` to list other names that must not be lowered:
--
--     require("lapis.moonscript.widget_optimizer").configure skip: {"time"}

import escape from require "lapis.html"

loadstring = loadstring or load
unpack = unpack or table.unpack

-- must match the list in lapis.html
VOID_TAGS = {name, true for name in *{
  "area", "base", "br", "col", "command", "embed", "hr", "img", "input",
  "keygen", "link", "meta", "param", "source", "track", "wbr"
}}

-- `table` and `select` are left out, the builder resolves those names to the
-- Lua globals
ELEMENT_TAGS = {name, true for name in *{
  "a", "abbr", "address", "area", "article", "aside", "audio", "b", "base",
  "blockquote", "body", "br", "button", "canvas", "caption", "cite", "code",
  "col", "colgroup", "datalist", "dd", "del", "details", "dfn", "dialog",
  "div", "dl", "dt", "em", "embed", "fieldset", "figcaption", "figure",
  "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header",
  "hr", "html", "i", "iframe", "img", "input", "ins", "kbd", "label",
  "legend", "li", "link", "main", "map", "mark", "meta", "meter", "nav",
  "noscript", "object", "ol", "optgroup", "option", "p", "param", "picture",
  "pre", "progress", "q", "s", "samp", "script", "section", "small",
  "source", "span", "strong", "style", "sub", "summary", "sup", "tbody",
  "td", "textarea", "tfoot", "th", "thead", "time", "title", "tr", "u", "ul",
  "var", "video", "wbr"

  "svg", "path", "circle", "g", "rect", "line", "polygon", "polyline"
}}

INVALID_ATTRIBUTE_NAME = "[%s%c\"'>/=]"

-- temporaries are locals of the block they are emitted in
MAX_TEMPS = 100

-- Lua allows 200 locals in a function. Temporaries are only added while the
-- estimated count for the function stays under this
MAX_FUNCTION_LOCALS = 150

-- an upper estimate of the locals the compiled function will have, counting
-- the hidden ones MoonScript adds for loops, comprehensions and the like
estimate_locals = do
  count_refs = (node) ->
    return 0 unless type(node) == "table"
    return 1 if node[1] == "ref"

    count = 0
    for k, v in pairs node
      if type(k) == "number" and k > 0
        count += count_refs v
    count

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
          count += count_refs a
      when "import", "local", "declare_with_shadows", "declare"
        if type(a) == "table"
          count += #a + 1
      when "for"
        if type(a) == "string" and type(b) == "table"
          count += 5
      when "foreach"
        if type(a) == "table" and type(b) == "table"
          count += count_refs(a) + #a + 5
      when "with", "switch", "comprehension", "tblcomprehension", "class", "if", "unless"
        count += 3

    for k, v in pairs node
      if type(k) == "number" and k > 0
        count += walk v

    count

  (fn) ->
    count = #fn[2] + 1
    for stm in *fn[5]
      count += walk stm
    count

is_node = (node, kind) ->
  type(node) == "table" and node[1] == kind

-- every name that is declared, assigned or imported anywhere in the tree. A
-- tag with one of these names is never lowered since it may be a local
collect_bound_names = do
  collect_refs = (node, names) ->
    return unless type(node) == "table"
    if node[1] == "ref" and type(node[2]) == "string"
      names[node[2]] = true
      return

    for k, v in pairs node
      if type(k) == "number" and k > 0
        collect_refs v, names

  collect_name_list = (list, names) ->
    return unless type(list) == "table"
    for item in *list
      if type(item) == "string"
        names[item] = true
      else
        collect_refs item, names
        if is_node(item, "colon") and type(item[2]) == "string"
          names[item[2]] = true

  -- lists of names look like nodes when a name matches a node type, so the
  -- shape of each node is checked before it's read
  walk = (node, names) ->
    return unless type(node) == "table"

    a, b, c = node[2], node[3], node[4]

    switch node[1]
      when "assign"
        if type(a) == "table" and type(b) == "table"
          for target in *a
            collect_refs target, names
      when "update"
        if type(a) == "table" and type(b) == "string"
          collect_refs a, names
      when "import", "local", "export", "declare_with_shadows", "declare"
        collect_name_list a, names
      when "fndef"
        if type(a) == "table" and (c == "slim" or c == "fat")
          for arg in *a
            continue unless type(arg) == "table"
            name = arg[1]
            -- `(@name) =>` and `(@@name) =>` also declare a local
            if is_node(name, "self") or is_node(name, "self_class")
              name = name[2]

            if type(name) == "string"
              names[name] = true
      when "for"
        if type(a) == "string" and type(b) == "table"
          names[a] = true
      when "foreach"
        if type(a) == "table" and type(b) == "table"
          collect_name_list a, names
      when "class"
        if type(a) == "string"
          names[a] = true
        else
          collect_refs a, names

    for k, v in pairs node
      if type(k) == "number" and k > 0
        walk v, names

  (tree) ->
    names = {}
    walk tree, names
    names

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

  compile = require "moonscript.compile"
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

-- A builder call is converted into a list of operations:
--
--   {"static", string}               html written as is
--   {"eval", name, node}             store an expression in a temporary
--   {"hold", name, extra, node}      store every value of an expression
--   {"attr", name, node}             write an attribute with a runtime value
--   {"escaped", nodes, guard, extra} pass nodes to write_escaped
--   {"raw", nodes, guard, extra}     pass nodes to write
--
-- With guard the operation only runs if the first node is truthy. The builder
-- stops writing at the first false or nil argument that follows another.
--
-- The builder evaluates every argument before it writes anything. To keep
-- that order, an argument is stored in a temporary when evaluating it could
-- run other code, or when a later argument could change what it evaluates to.
class Lowering
  new: (@bound_names, @used_names) =>
    @temp_count = 0
    @lowered_count = 0
    @temp_budget = 0

  -- lower the body of a function, limiting temporaries to what fits
  function_body: (fn) =>
    outer_budget = @temp_budget
    @temp_budget = math.min MAX_TEMPS, MAX_FUNCTION_LOCALS - estimate_locals fn
    fn[5] = @statements fn[5]
    @temp_budget = outer_budget

  temp_name: =>
    while true
      @temp_count += 1
      name = "_wo_#{@temp_count}"
      return name unless @used_names[name]

  tag_name: (node) =>
    return nil unless is_node(node, "chain") and #node == 3
    ref, call = node[2], node[3]
    return nil unless is_node(ref, "ref") and is_node(call, "call")
    name = ref[2]
    return nil if @bound_names[name]

    if name == "text" or name == "raw" or ELEMENT_TAGS[name]
      name

  -- slots are {container, key, force} for each runtime argument in the order
  -- the builder evaluates them
  hoist: (ops, slots, pos) =>
    last_call = 0
    first_attr = nil
    for i, slot in ipairs slots
      unless is_pure slot[1][slot[2]]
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
    name = @tag_name node
    return nil unless name

    pos = node[-1]
    args = node[3][2]
    is_element = name != "text" and name != "raw"

    ops = {}
    writes = {}
    slots = {}
    has_attributes = false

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
      elseif first != nil
        -- a first argument of unknown type could be a table of attributes
        return nil unless is_truthy first

    contents = [args[i] for i=(has_attributes and 2 or 1),#args]

    for arg in *contents
      return nil if is_node arg, "table"

    void = is_element and VOID_TAGS[name]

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
      if value = literal_value arg
        table.insert writes, {"static", name == "raw" and value or escape value}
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
        elseif k == 1 and guard
          -- evaluated once, then tested and written
          not is_node node, "ref"

        table.insert slots, {nodes, k, force}

      table.insert writes, {name == "raw" and "raw" or "escaped", nodes, guard}
      break

    if is_element and not (void and #contents == 0)
      table.insert writes, {"static", "</#{name}>"}

    return nil unless next writes

    @hoist ops, slots, pos

    -- one more local is used for the buffer
    return nil if @count_temps(ops) + 1 > @temp_budget

    for op in *writes
      if nodes = (op[1] == "escaped" or op[1] == "raw") and op[2]
        op[4] = nodes.extra
        nodes.extra = nil

      table.insert ops, op

    @lowered_count += 1
    ops

  emit: (ops, pos) =>
    merged = {}
    for op in *ops
      last = merged[#merged]
      if op[1] == "static" and last and last[1] == "static"
        last[2] ..= op[2]
      else
        table.insert merged, {unpack op}

    buffer_calls = 0
    for op in *merged
      buffer_calls += 1 unless op[1] == "eval"

    self_buffer = {"self", "_buffer", [-1]: pos}

    buffer = if buffer_calls > 1
      {"ref", @temp_name!, [-1]: pos}
    else
      self_buffer

    call = (method, args) ->
      {
        "chain"
        buffer
        {"colon", method}
        {"call", args}
        [-1]: pos
      }

    out = {}

    unless buffer == self_buffer
      table.insert out, {"assign", {buffer}, {self_buffer}, [-1]: pos}

    for op in *merged
      table.insert out, switch op[1]
        when "static"
          call "write", { string_node op[2], pos }
        when "eval"
          {"assign", {{"ref", op[2], [-1]: pos}}, {op[3]}, [-1]: pos}
        when "hold"
          {"assign", {{"ref", op[2], [-1]: pos}, {"ref", op[3], [-1]: pos}}, {call "hold", {op[4]}}, [-1]: pos}
        when "attr"
          call "attr", { string_node(op[2], pos), op[3] }
        when "escaped", "raw"
          write = if op[4]
            call op[1] == "raw" and "write_held" or "write_escaped_held", { op[2][1], op[4] }
          else
            call op[1] == "raw" and "write" or "write_escaped", op[2]

          if op[3]
            {"if", op[2][1], {write}, [-1]: pos}
          else
            write

    if #out == 1 and out[1][1] == "chain"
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

  -- lower the bodies of blocks that were passed as tag content
  blocks: (ops) =>
    for op in *ops
      switch op[1]
        when "eval"
          if is_block op[3]
            @function_body op[3]
        when "escaped", "raw"
          for node in *op[2]
            if is_block node
              @function_body node

  -- neighbouring builder calls are joined so their static html is written
  -- together
  statements: (stms) =>
    return stms unless type(stms) == "table"

    out = {}
    local pending, pending_pos

    flush = ->
      if pending
        table.insert out, @emit pending, pending_pos
        pending = nil

    for stm in *stms
      ops = @lower_call stm

      unless ops
        flush!
        table.insert out, @statement stm
        continue

      @blocks ops

      if pending and @count_temps(pending) + @count_temps(ops) + 1 > @temp_budget
        flush!

      if pending
        for op in *ops
          table.insert pending, op
      else
        pending = ops
        pending_pos = stm[-1]

    flush!
    out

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
        @function_body value

optimize = (tree, opts) ->
  bound_names = collect_bound_names tree

  if opts and opts.skip
    for name in *opts.skip
      bound_names[name] = true

  lowering = Lowering bound_names, collect_used_names(tree)

  for stm in *tree
    if is_node(stm, "class") and type(stm[3]) == "table" and stm[3][1]
      lowering\class_body stm[4]

  tree, lowering.lowered_count

-- the module is the transform. `configure` returns a transform with options:
--   skip: names that are never lowered
setmetatable {
  configure: (opts) ->
    (tree) -> optimize tree, opts
}, {
  __call: (tree) => optimize tree
}
