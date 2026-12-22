
import sorted_pairs from require "spec.helpers"

parse = require "moonscript.parse"
compile = require "moonscript.compile"

loadstring = loadstring or load

-- compile a widget body, returning the class, how many calls were lowered,
-- and how many blocks were moved into their method
load_widget = (body, optimized) ->
  code = "import Widget from require 'lapis.html'\nclass Test extends Widget\n" .. body
  tree = assert parse.string code

  local count, inlined, rewritten, direct
  if optimized
    optimize = require "lapis.moonscript.widget_optimizer"
    if type(optimized) == "table"
      optimize = optimize.configure optimized

    tree, count, inlined, rewritten, direct = optimize tree

  lua_code = assert compile.tree tree
  assert(loadstring(lua_code))!, count, inlined, rewritten, direct

-- attributes are written in sorted order in these cases so the regular
-- builder, running with sorted pairs, has the same output
cases = {
  {
    "static elements"
    [[
  content: =>
    div class: "one", "hello"
    span "world"
    text " & "
    raw "<hr>"
    br!
    img alt: "", src: "a.png"
    p!
]]
    lowered: 7
  }

  {
    "element calls with a literal name"
    [[
  content: =>
    element "table", class: "a", ->
      element "tr", ->
        td @v
    element "select", name: "x", ->
      option value: "1", "One"
    element "img", src: "a.png"
    element "br"
    element "feFuncR", type: "discrete"
    element "td", @v
    element "td", @attrs
    element "span", @attrs, "x"
    element @name, "dynamic name"
    element "text", "not the text function"
]]
    props: { v: "<v>", attrs: { class: "k" }, name: "em" }
    lowered: 11
    inlined: 3
  }

  {
    "calls that are made on the buffer"
    [[
  content: =>
    div @attrs, -> text "in block"
    out = capture -> span "captured"
    raw out, "<hr>"
    @each (item) ->
      a href: item.url, item.name
      text item.a, item.b
    element @tag, "dynamic name"
    nobr "unknown name"
    text!
    @with_default!

  each: (fn) => fn url: "/u?a=1&b=2", name: "<n>", a: 1, b: "<b>"

  with_default: (label=capture(-> span "default")) => raw label
]]
    props: { attrs: { class: "k" }, tag: "em" }
    lowered: 4
  }

  {
    "dynamic attributes"
    [[
  content: =>
    a class: "link", "data-id": @id, href: @url, @title
    input checked: @yes, disabled: @no, name: "field", value: @missing
    div class: {"one", two: @yes, three: @no}, id: "a#{@id}"
    div class: {}
    span title: @unsafe
]]
    props: { url: "/a?b=1&c=2", id: 55, title: "A <b> & C", yes: true, no: false, unsafe: [["quoted" 'single' <tag>]] }
    lowered: 5
  }

  {
    "content types"
    [[
  content: =>
    div @str
    div class: "x", @str
    div class: "x", @num
    div class: "x", @list
    div class: "x", @missing
    div class: "x", @no
    div class: "x", @missing, "after nil"
    div class: "x", "before", @missing, "after nil"
    div "first", @no, "after false"
    div "#{@num} items"
    text @str, @missing, "dropped"
    text @num
    raw @html
    raw "<b>", @html, "</b>"
    raw "<b>", @missing, "</b>"
]]
    props: { str: "a < b", num: 12, list: {"x<", "y>"}, no: false, html: "<i>raw</i>" }
    lowered: 15
  }

  {
    "blocks and control flow"
    [[
  content: =>
    ul class: "list", ->
      for item in *@items
        li class: "item", ->
          a href: item.url, item.name
          text " "
          if item.count
            span class: "count", item.count
          else
            em "none"
    div ->
      span "a" if @yes
      span "b" unless @yes
      switch @kind
        when "x"
          b "is x"
        else
          i "not x"
      with @obj
        strong .name
      n = 0
      while n < 2
        n += 1
        u n
]]
    props: {
      yes: true, kind: "x", obj: { name: "obj & co" }
      items: { {url: "/1", name: "One", count: 3}, {url: "/2", name: "Two <2>"} }
    }
    -- `strong .name` and `u n` have a first argument of unknown type
    lowered: 13
  }

  {
    "calls are evaluated before the tag is written"
    [[
  content: =>
    div class: "a", title: @write_now("one"), @write_now("two")
    span class: "b", @write_now "three"

  write_now: (value) =>
    text "[#{value}]"
    value
]]
    lowered: 3
  }

  {
    "calls that return more than one value"
    [[
  content: =>
    text @pair!
    raw @pair!
    div class: "a", @pair!
    div class: "b", @none!
    div class: "c", @nothing_then!
    span "first", @pair!
    em class: "e", @label, @pair!
    div class: "d", if @label then @pair! else "single"
    div class: "f", unless @label then "single" else @pair!
    div class: "g", switch @label
      when "L" then @pair!
      else "single"
    @all "x", "y", "z"

  pair: => "one<", "two>"
  none: =>
  nothing_then: => nil, "dropped"
  all: (...) =>
    text ...
    p class: "v", ...
]]
    props: { label: "L" }
    -- the em has a runtime value before the call and is left for the builder
    lowered: 11
  }

  {
    "arguments read before a later call changes them"
    [[
  content: =>
    @val = "old"
    div title: @val, @change!
    current = "old"
    change_local = ->
      current = "new"
      "ok"
    div "data-a": current, title: "#{current}!", change_local!
    div class: "last", @val, current
    @val = "old"
    div "#{@val}", @change!, "!"

  change: =>
    @val = "new"
    "ok"
]]
    lowered: 4
  }

  {
    "expressions that run metamethods"
    [[
  content: =>
    obj = setmetatable {}, {
      __index: (key) =>
        text "[index #{key}]"
        "ok"
      __concat: (other) =>
        text "[concat]"
        "joined"
      __tostring: =>
        text "[tostring]"
        "str"
    }

    div title: obj.x, "x"
    div class: "a", obj.y
    div class: "b", obj .. "z"
    div class: "c", "#{obj}"
    span "#{obj}"

    label = "old"
    changes = setmetatable {}, __tostring: ->
      label = "new"
      "ok"

    div title: changes, label
    label = "old"
    div "data-a": changes, "data-b": label
    label = "old"
    div class: {changes}, id: label, label
]]
    lowered: 8
  }

  {
    "locals named like generated temporaries"
    [[
  content: =>
    _wo_1 = "old"
    _wo_3 = "kept"
    text @pair!
    div class: "a", @pair!
    text _wo_1, _wo_3

  pair: => "new"
]]
    lowered: 3
  }

  {
    "blocks moved into the method"
    [[
  content: =>
    count = 0
    div class: "outer", ->
      count += 1
      inner = "one"
      span class: "a", -> text inner
      ul ->
        for item in *@items
          li class: "item", "data-n": item, ->
            count += 1
            b item
            em -> text count
    p count
    div ->
    div "before ", -> text "middle"
    div (-> text "first"), " then ", -> text "last"
    section -> "a value that is not written"
    span class: "s", -> @helper "x"
    div -> text "decorated" if @items
    div -> text "hidden" unless @items

  helper: (v) =>
    i -> text v
    v
]]
    props: { items: {"x", "y"} }
    lowered: 21
    inlined: 12
  }

  {
    "locals in a block that is moved into the method"
    [[
  content: =>
    name = "outer"
    div ->
      name = "changed"
      other = "block local"
      span other
    span name
    span type(other)

    fns = {}
    ul ->
      for i=1,3
        li ->
          n = i * 2
          table.insert fns, -> n
    for fn in *fns
      text fn!, " "

    div ->
      x = "first"
      div ->
        x = "second"
        y = "inner"
        text x, y
      text x, type(y)
]]
    lowered: 10
    inlined: 5
  }

  {
    "blocks that are left as functions"
    [[
  content: =>
    div class: "a", ->
      return unless @show
      text "shown"

    div class: "b", ->
      if @show
        return text "early"
      text "late"

    div class: "d", (-> text "block"), @label
    text -> span "in text"
    raw -> span "in raw"
    div class: "e", (using nil) -> text "using"
    div class: "f", => text "fat"
]]
    props: { show: true, label: "L" }
    lowered: 12
    inlined: 0
  }

  {
    "strings that need encoding"
    [==[
  content: =>
    div title: "quote \" and \\ slash", "line\nbreak\ttab"
    raw '<a href="x">it\'s</a>'
    raw [=[long [[string]]
with lines]=]
]==]
    lowered: 3
  }

  {
    "a first argument with a type that isn't known"
    [[
  content: =>
    type = -> "shadowed"
    opts = { class: "dynamic", "from table" }
    div opts
    div opts, "table from variable"
    span @str
    span @num
    span @missing
    span @fn
    td @str, " and ", @num
    td @missing, "after nil"
    td @one!
    td @many!
    td @attrs_and_content!
    for value in *@list
      li value

  one: => "<one>"
  many: => "a", "<b>", "c"
  attrs_and_content: => { id: "x" }, "y", "<z>"
]]

    props: {
      str: "a <string>"
      num: 12
      fn: -> raw "<hr>"
      list: { "x", 5, { class: "c", "y" }, "<z>" }
    }
    lowered: 12
  }

  {
    "calls that are left for the builder"
    [[
  content: =>
    div {"array", "content"}
    div class: "x", {"array", "content"}
    img @maybe
    element "raw", "thing"
    capture -> div "captured"
    @helper -> span "block passed to method"
    fn = -> span "assigned block"
    fn!

  helper: (fn) =>
    fn!
]]
    lowered: 0
  }

  {
    "class methods and plain functions are left alone"
    [[
  @make: => div "class method"
  helper: -> div "no self"
  content: =>
    div "instance"
]]
    lowered: 1
  }
}

describe "lapis.moonscript.widget_optimizer", ->
  sorted_pairs!

  for {name, body, :props, :lowered, :inlined} in *cases
    it "has the same output for #{name}", ->
      plain = load_widget body
      optimized, count, inlined_count = load_widget body, true

      expected = plain(props)\render_to_string!
      assert.same expected, optimized(props)\render_to_string!
      assert.same lowered, count
      assert.same inlined, inlined_count if inlined

  it "doesn't lower a title tag shadowed by a local", ->
    Test = load_widget [[
  content: =>
    title = "x"
    div title
]], true

    assert.same "<div>x</div>", Test!\render_to_string!

  it "writes attributes in source order", ->
    Test = load_widget [[
  content: =>
    a href: @url, class: "z", "aria-label": "b", "x"
]], true

    assert.same [[<a href="/u" class="z" aria-label="b">x</a>]], Test(url: "/u")\render_to_string!

  it "handles names that match syntax node types", ->
    Test = load_widget [[
  content: =>
    import assign, update, fndef, foreach, declare from @names
    div class: "a", assign, update, fndef, foreach, declare
    @helper "x", "y"
    for ref, chain in pairs {k: "v"}
      span title: ref, chain

  helper: (assign, fndef="d", update, foreach, declare, ref) =>
    div class: "b", assign, fndef
]], true

    names = { assign: "1", update: "2", fndef: "3", foreach: "4", declare: "5" }
    assert.same [[<div class="a">12345</div><div class="b">xy</div><span title="k">v</span>]], Test(:names)\render_to_string!

  it "leaves a call with too many runtime values for the builder", ->
    attrs = table.concat ["a#{i}: @v" for i=1,205], ", "
    body = "  content: =>\n    div #{attrs}\n    span title: @v\n"

    plain = load_widget body
    optimized, count = load_widget body, true

    assert.same 1, count
    assert.same plain(v: "x")\render_to_string!, optimized(v: "x")\render_to_string!

  it "doesn't lower a tag shadowed by a self argument", ->
    body = [[
  content: =>
    @row (v) -> text "called:#{v}"
    @class_row (v) -> text "class:#{v}"
    p "end"

  row: (@label) => label "hi"
  class_row: (@@title) => title "there"
]]
    plain = load_widget body
    optimized, count = load_widget body, true

    assert.same 1, count
    assert.same "called:hiclass:there<p>end</p>", plain!\render_to_string!
    assert.same "called:hiclass:there<p>end</p>", optimized!\render_to_string!

  it "lowers a tag that is only a local somewhere else", ->
    body = [[
  content: =>
    img src: "a.png"
    @helper "x"
    do
      span = "inner"
      text span
    span "after"
    p "before"
    p = "local"
    text p

  helper: (img) => text img
]]
    plain = load_widget body
    optimized, count = load_widget body, true

    assert.same 6, count
    assert.same [[<img src="a.png"/>xinner<span>after</span><p>before</p>local]], plain!\render_to_string!
    assert.same plain!\render_to_string!, optimized!\render_to_string!

    -- the value of a new local is read before the local is in scope, unless
    -- it's a function
    body = [[
  content: =>
    text = text
    text "hello"
    span = (n) -> n > 0 and span(n - 1) or "done"
    text span 2
]]
    assert.same "hellodone", load_widget(body)!\render_to_string!
    assert.same "hellodone", load_widget(body, true)!\render_to_string!

    -- a name declared with export is a global, the file is left as it is
    exported, count = load_widget "  content: =>\n    export thing = \"x\"\n    div thing\n", true
    assert.same 0, count
    assert.same "<div>x</div>", exported!\render_to_string!

  it "doesn't lower names passed to globals", ->
    body = [[
  content: =>
    app_fn "z"
    loadfile "missing.lua"
    div "y"
]]
    _G.app_fn = (v) -> "not an element"
    finally -> _G.app_fn = nil

    plain = load_widget body
    optimized, count = load_widget body, globals: {"app_fn"}

    assert.same 1, count
    assert.same "<div>y</div>", plain!\render_to_string!
    assert.same "<div>y</div>", optimized!\render_to_string!

    -- without the option the global is not known about, a global that Lua
    -- provides is
    unlisted = load_widget body, true
    assert.same "<app_fn>z</app_fn><div>y</div>", unlisted!\render_to_string!

  it "calls the builders of the buffer for html_5 and names passed to skip", ->
    code = [=[
import Widget from require 'lapis.html'
class Test extends Widget
  content: =>
    html_5 class: "page", ->
      @with_builder ->
        shout "inside", -> em "block"
      shout "after"

  with_builder: (fn) =>
    buffer = @_buffer
    before = buffer.builders
    buffer.builders = setmetatable {
      shout: (buffer, value, block) ->
        buffer\write value\upper!
        block! if block
    }, __index: before
    fn!
    buffer.builders = before
]=]
    optimize = require "lapis.moonscript.widget_optimizer"
    load_code = (transform) ->
      tree = assert parse.string code
      local direct
      if transform
        tree, _, _, _, direct = transform tree
      lua_code = assert compile.tree tree
      assert(loadstring lua_code)!, direct, lua_code

    plain = load_code!
    optimized, direct, lua_code = load_code optimize.configure skip: {"shout"}

    assert.same 2, direct
    for call in *{':build("html_5", {', ':build("shout", "inside", function()', ':build("shout", "after")'}
      assert lua_code\find(call, 1, true), "missing #{call} in:\n#{lua_code}"

    expected = [[<!DOCTYPE HTML><html class="page">INSIDE<em>block</em><shout>after</shout></html>]]
    assert.same expected, plain!\render_to_string!
    assert.same expected, optimized!\render_to_string!

  it "runs methods of other classes called with the rendering widget", ->
    code = [[
import Widget from require "lapis.html"
class Base extends Widget
  layout_js: (name) =>
    script type: "text/javascript", "init(#{name})"
  content: =>
    div class: "base", -> @layout_js "base"

class Child extends Base
  layout_js: (...) =>
    div class: "before", @label
    @_buffer\call super.layout_js, @, ...
    div class: "after", @label

class Other extends Widget
  content: =>
    section class: "other", ->
      @_buffer\call Child.layout_js, @, "other"

{ :Child, :Other }
]]
    build = (optimized) ->
      tree = assert parse.string code
      if optimized
        tree = require("lapis.moonscript.widget_optimizer") tree
      lua_code = assert compile.tree tree
      assert(loadstring(lua_code))!

    plain, optimized = build(false), build(true)

    for name in *{"Child", "Other"}
      expected = plain[name](label: "L")\render_to_string!
      assert.truthy expected\find "init", 1, true
      assert.same expected, optimized[name](label: "L")\render_to_string!

  it "keeps writing after the widget renders itself again", ->
    body = [[
  content: =>
    return span class: "inner", @label if @inner
    div class: "a", @label
    @inner = true
    inner = @render_to_string!
    @inner = false
    div class: "b", inner
]]
    plain = load_widget body
    optimized = load_widget body, true

    expected = [[<div class="a">L</div><div class="b">&lt;span class=&quot;inner&quot;&gt;L&lt;/span&gt;</div>]]
    assert.same expected, plain(label: "L")\render_to_string!
    assert.same expected, optimized(label: "L")\render_to_string!

  it "fails when a lowered method is called on a widget that isn't rendering", ->
    body = [[
  content: =>
    return if @label == "other"
    other = @@ label: "other"
    other\render_to_string!
    other\cell "x"

  cell: (v) => td class: "c", v
]]
    optimized = load_widget body, true
    ok, err = pcall -> optimized(label: "L")\render_to_string!
    assert.falsy ok
    assert.truthy err\match "a nil value"

  it "leaves calls for the builder in a function with many locals", ->
    locals = table.concat ["    l#{i} = #{i}" for i=1,197], "\n"
    body = "  content: =>\n#{locals}\n    div class: 'a', @x.y, @x.z\n    span -> div class: 'b', @x.y, @x.z\n"

    plain = load_widget body
    optimized, count = load_widget body, true

    -- the block passed to span is its own function
    assert.same 1, count
    props = x: {y: "y", z: "z"}
    assert.same plain(props)\render_to_string!, optimized(props)\render_to_string!

  it "moves blocks into a method with many locals while they fit", ->
    nest = (depth, locals_per_level) ->
      lines = {"  content: =>"}
      for d=1,depth
        indent = string.rep "  ", d + 1
        for i=1,locals_per_level
          table.insert lines, "#{indent}l#{d}_#{i} = #{i}"
        table.insert lines, "#{indent}div class: 'd#{d}', title: @x.y, ->"
      table.insert lines, "#{string.rep "  ", depth + 2}span title: @x.y, @x.z"
      table.concat(lines, "\n") .. "\n"

    props = x: {y: "y", z: "z"}

    for {depth, per_level, expect_inlined} in *{
      {5, 5, true}
      {30, 1, true}
      {12, 20, false}
      {60, 4, false}
    }
      body = nest depth, per_level
      plain = load_widget body
      optimized, count, inlined = load_widget body, true

      assert.same plain(props)\render_to_string!, optimized(props)\render_to_string!
      -- blocks that don't fit stay functions, with their own locals
      if expect_inlined
        assert.same depth, inlined
      else
        assert.truthy inlined < depth

  it "counts the hidden locals of statements around lowered calls", ->
    props = {
      items: {"x"}, a: "a", b: "b", des: {1, {2, 3}}
    }

    for {name, line} in *{
      {"loop over a list", "for v in *@items\n      text v"}
      {"loop over a slice", "for v in *@items[1,]\n      text v"}
      {"destructuring", "{p, {q, r}} = @des"}
      {"expression statement", "@a and @b"}
      {"comprehension", "[v for v in *@items]"}
      {"switch", "switch @a\n      when 'a'\n        text 'a'"}
      {"with", "with @des\n      text .n"}
    }
      for count in *{60, 120, 190}
        lines = {"  content: =>"}
        for i=1,count
          table.insert lines, "    " .. line
        for i=1,60
          table.insert lines, "    div class: @a, @b"
        for d=1,20
          table.insert lines, "#{string.rep "  ", d + 1}div class: @a, title: @b, ->"
        table.insert lines, "#{string.rep "  ", 22}text 'x'"
        body = table.concat(lines, "\n") .. "\n"

        ok, plain = pcall load_widget, body
        -- the method itself has too many locals
        continue unless ok

        -- without the check that the result loads, so the estimate is tested
        loaded, optimized = pcall load_widget, body, verify: false
        assert loaded, "#{name} x#{count}: #{optimized}"
        assert.same plain(props)\render_to_string!, optimized(props)\render_to_string!

  it "leaves a block with a break or continue for a loop around the tag", ->
    optimize = require("lapis.moonscript.widget_optimizer").configure verify: false

    count_inlined = (body) ->
      select 3, optimize assert parse.string "class Test extends Widget\n  content: =>\n" .. body

    assert.same 0, count_inlined "    for i=1,2\n      div -> continue\n"
    assert.same 0, count_inlined "    for i=1,2\n      div -> break\n"
    assert.same 1, count_inlined "    div ->\n      for i=1,2\n        continue if i == 1\n        text i\n"

  it "returns code that loads when the result goes over a limit of Lua", ->
    -- with self this is every local a function can have, there isn't one
    -- left for the buffer
    names = ["v#{i}" for i=1,199]
    body = "  content: =>\n    #{table.concat names, ", "} = 1\n    div class: 'd', v1\n"

    plain = load_widget body
    assert.has_error -> load_widget body, verify: false

    optimized, count = load_widget body, true
    assert.same 0, count
    assert.same plain!\render_to_string!, optimized!\render_to_string!

  it "reads a global once, before anything is written for the tag", ->
    body = [=[
  content: =>
    td counted_value
    div class: "x", counted_value
    td "length: ", buffer_length
    @local_value = "y"
    span class: "z", @local_value, buffer_length

  helper: (buffer_length) => buffer_length
]=]

    render = (optimized) ->
      reads = 0
      old = getmetatable _G
      setmetatable _G, __index: (name) =>
        switch name
          when "counted_value"
            reads += 1
            reads
          when "buffer_length"
            #table.concat current_buffer

      ok, out = pcall ->
        buffer = {}
        rawset _G, "current_buffer", buffer
        load_widget(body, optimized)!\render buffer
        table.concat buffer

      rawset _G, "current_buffer", nil
      setmetatable _G, old
      assert ok, out
      out, reads

    out, reads = render true
    assert.same {render!}, {out, reads}
    assert.same 2, reads

  it "lowers without type tests when a method has no upvalue to spare", ->
    names = ["u#{i}" for i=1,60]
    code = "#{table.concat names, ", "} = #{table.concat ["'#{n}'" for n in *names], ", "}\n" ..
      "class Test extends Widget\n  content: =>\n    text #{table.concat names, ", "}\n" ..
      "    div class: 'a', 'static'\n    td @v\n"

    -- Lua 5.1 and LuaJIT allow 60 upvalues, some builds allow more
    load_upvalues = (n) ->
      vars = ["v#{i}" for i=1,n]
      loadstring "local #{table.concat vars, ", "}\nreturn function() return #{table.concat vars, ", "} end"

    optimize = require "lapis.moonscript.widget_optimizer"
    tree, count = optimize assert parse.string code
    assert.same load_upvalues(61) and 3 or 2, count
    assert loadstring (compile.tree tree)

  it "writes static html at the edges of a block with the tag around it", ->
    writes = (body) ->
      code = "import Widget from require 'lapis.html'\nclass Test extends Widget\n" .. body
      optimize = require "lapis.moonscript.widget_optimizer"
      lua_code = assert compile.tree (optimize assert parse.string code)
      select 2, lua_code\gsub ":write%(", ""

    assert.same 1, writes [=[
  content: =>
    div class: "a", ->
      span "b"
      element "table", -> tr -> td "c"
    p "d"
]=]

    assert.same 2, writes [=[
  content: =>
    div ->
      span "a"
      @helper!
      span "b"
]=]

  it "calls the buffer for names that its scope provides", ->
    code = [=[
import Widget from require 'lapis.html'
class Test extends Widget
  content: =>
    widget @child
    render "some.module"
    div @attrs, -> text @a, @b
    @each (item) -> a href: item.url, capture -> raw item.html
    nobr "any name"
    html_5!
    @callback text
    @later = => div "another self"
    td @value
]=]
    optimize = require "lapis.moonscript.widget_optimizer"
    tree, lowered, inlined, rewritten = optimize assert parse.string code
    lua_code = assert compile.tree tree

    assert.same 8, rewritten
    for call in *{":render_widget(self.child)", ':render("some.module")', ':element("div", self.attrs', ':element("a", {', ":capture(function()", ":write(item.html)", ':build("html_5")'}
      assert lua_code\find(call, 1, true), "missing #{call} in:\n#{lua_code}"

    -- the builder is called on the buffer when the value is a table
    assert lua_code\find(':element("td", _wo_', 1, true), "missing element call for td in:\n#{lua_code}"
    assert.falsy lua_code\find "td%("

    -- any global that Lua doesn't provide is the name of a tag
    assert lua_code\find("<nobr>any name</nobr>", 1, true), "missing nobr in:\n#{lua_code}"

    -- a name that isn't called is read from the scope
    assert lua_code\find("self:callback(_wo_1.scope.text)", 1, true), "missing scope read in:\n#{lua_code}"

    -- a function with a self of its own
    assert lua_code\find('div("another self")', 1, true), "missing div call in:\n#{lua_code}"

  it "captures a function passed to content_for", ->
    Request = require "lapis.request"
    code = [=[
import Widget from require 'lapis.html'
write_to = (w) -> -> w._buffer\write "from outside"
class Test extends Widget
  content: =>
    @content_for "head", -> title "Title"
    @content_for "outside", write_to @
]=]
    optimize = require "lapis.moonscript.widget_optimizer"

    for optimized in *{false, true}
      tree = assert parse.string code
      tree = optimize tree if optimized
      widget = assert(loadstring (compile.tree tree))!!
      helper = setmetatable {}, __index: Request.__base
      widget\include_helper helper
      widget\render_to_string!

      assert.same {
        _content_for_head: "<title>Title</title>"
        _content_for_outside: "from outside"
      }, helper

  it "only keeps a block in its own scope when it declares a name", ->
    scopes = (body) ->
      code = "import Widget from require 'lapis.html'\nclass Test extends Widget\n" .. body
      optimize = require "lapis.moonscript.widget_optimizer"
      lua_code = assert compile.tree (optimize assert parse.string code)
      -- the class is compiled into a scope as well
      select(2, lua_code\gsub "\n%s*do%f[\n]", "") - 1

    assert.same 0, scopes [=[
  content: =>
    div -> section -> ul ->
      @helper!
      li -> @helper! if @a
]=]

    assert.same 1, scopes [=[
  content: =>
    div -> section ->
      name = @name
      @helper name
]=]

    -- these are compiled with a local in front of them
    assert.same 4, scopes [=[
  content: =>
    div -> @items.first
    div ->
      for item in *@items
        text "x"
    div ->
      switch @kind
        when 1
          text "one"
    div -> text "x" for item in *@items
]=]

  it "leaves very large functions alone", ->
    -- LuaJIT can't load a loop with too much code in it
    lines = {"  content: =>", "    for item in *@items", "      div ->"}
    for i=1,1500
      table.insert lines, "        div class: item.c, -> text item.name"
    body = table.concat(lines, "\n") .. "\n"

    plain = load_widget body
    optimized, count, inlined = load_widget body, verify: false

    -- the outer div and the calls in the small blocks are lowered
    assert.same 1501, count
    assert.same 0, inlined

    props = items: {{c: "c", name: "n"}}
    assert.same plain(props)\render_to_string!, optimized(props)\render_to_string!

  it "lowers the methods of a class that is included into a widget", ->
    import Widget from require "lapis.html"
    optimize = require "lapis.moonscript.widget_optimizer"
    code = [[
class Helpers
  row: (v) =>
    li class: "row", v
    @plain v
  plain: (v) => "plain:#{v}"
]]
    load_helpers = (transform) ->
      tree = assert parse.string code
      local count, direct
      if transform
        tree, count, _, _, direct = transform tree
      lua_code = assert compile.tree tree
      assert(loadstring lua_code)!, count, direct

    render = (helpers) ->
      class Test extends Widget
        @include helpers
        content: => @row "x"
      Test!\render_to_string!

    helpers, count, direct = load_helpers optimize
    assert.same 1, count
    assert.same 2, direct
    assert.same [[<li class="row">x</li>]], render helpers
    assert.same render(load_helpers!), render helpers

    -- a method that writes nothing is still called with any self
    assert.same "plain:y", helpers.plain nil, "y"

  it "calls a direct function as it is", ->
    import Widget, _mark_direct from require "lapis.html"
    local in_content, in_helper, nested, in_nested

    class Test extends Widget
      content: _mark_direct =>
        in_content = debug.getinfo(1, "f").func
        @_buffer\write "a"
        @helper "b"
        nested = ->
          in_nested = debug.getinfo(1, "f").func
          @_buffer\write "c"
        @_buffer\write nested
        @plain!
        @_buffer\write @later "e"

      helper: _mark_direct (v) =>
        in_helper = debug.getinfo(1, "f").func
        @_buffer\write tostring v

      plain: => span "d"

      later: (v) => -> text tostring v

    assert.same "abc<span>d</span>e", Test!\render_to_string!

    -- there are no function environments after Lua 5.1
    if _G.setfenv
      assert.equal Test.__base.content, in_content
      assert.equal Test.__base.helper, in_helper
      assert.equal nested, in_nested
      assert.equal false, getmetatable getfenv in_content

  it "makes the methods that need no scope direct", ->
    code = [=[
import Widget from require 'lapis.html'
class Test extends Widget
  new: (opts) => super opts
  content: =>
    @seen = debug.getinfo(1, "f").func == @@__base.content
    div class: "a", -> text @name
    @tagged "x"
    @guarded "g"
    @valued "v"
    @untagged!
  guarded: (v) => strong v
  tagged: (v) =>
    li v, tostring 5
    @inner!
  untagged: =>
    tag = (=> nobr)!
    tag "n"
    @inner!
  inner: => span "i"
  valued: (v) =>
    tag = @name and em or b
    @wrap v, :tag, text
  wrap: (v, opts, write) =>
    opts.tag -> write v
]=]
    optimize = require "lapis.moonscript.widget_optimizer"
    load_code = (transform) ->
      tree = assert parse.string code
      local direct
      if transform
        tree, _, _, _, direct = transform tree
      lua_code = assert compile.tree tree
      assert(loadstring lua_code)!, direct

    plain = load_code!
    optimized, direct = load_code optimize

    -- not the constructor, and not a method with a function inside that has
    -- a self of its own and reads a global
    assert.same 6, direct

    widget = optimized name: "N"
    assert.same [[<div class="a">N</div><li>x5</li><span>i</span><strong>g</strong><em>v</em><nobr>n</nobr><span>i</span>]], widget\render_to_string!
    assert.same plain(name: "N")\render_to_string!, widget\render_to_string!

    -- there are no function environments after Lua 5.1
    if _G.setfenv
      assert.true widget.seen

  it "doesn't make an element for a reserved global that is missing", ->
    before, before_gcinfo = _G.ngx, _G.gcinfo
    _G.ngx = nil
    _G.gcinfo = nil
    finally ->
      _G.ngx = before
      _G.gcinfo = before_gcinfo

    body = [[
  content: =>
    text type ngx
    text type gcinfo
    element "ngx", "x"
]]
    plain = load_widget body
    optimized = load_widget body, true

    assert.same "nilnil<ngx>x</ngx>", plain!\render_to_string!
    assert.same "nilnil<ngx>x</ngx>", optimized!\render_to_string!

    if _G.setfenv
      import render_html from require "lapis.html"
      fn = _G.setfenv (-> text type tostring), { :type }
      assert.same "nil", render_html fn

  it "reads names that aren't called from the scope of the buffer", ->
    _G.app_label = (s) -> "[#{s}]"
    finally -> _G.app_label = nil

    body = [[
  content: =>
    local assign, fndef, update, foreach, chain
    strong = em
    strong "local"
    code = code
    {a, :b} = { i, b: u }
    count = 0
    count += 1
    for tag in *{code, a, b}
      tag count
    tags = { :s, [q]: "key" }
    tags.s tags[q]
    label = app_label
    text label type missing
    write = @flag and raw or text
    write "<br/>"
    with_default = (tag=sub) -> tag "default"
    with_default!
]]
    plain = load_widget body
    optimized, _, _, _, direct = load_widget body, true
    assert.same 1, direct

    expected = [[<em>local</em><code>1</code><i>1</i><u>1</u><s>key</s>[function]<br/><sub>default</sub>]]
    assert.same expected, plain(flag: true)\render_to_string!
    assert.same expected, optimized(flag: true)\render_to_string!

  it "renders the same when renders are interleaved", ->
    body = [[
  content: =>
    div class: "page", ->
      coroutine.yield!
      @section "rows #{@id}", ->
        for i=1,3
          @row i
          coroutine.yield!
      raw capture ->
        coroutine.yield!
        em "captured #{@id}"
      later = @later!
      coroutine.yield!
      div later
      if @depth
        widget @@ id: "#{@id}.child"
      tag = (=> nobr)!
      tag "tail #{@id}"

  section: (title, fn) =>
    section ->
      h2 title
      coroutine.yield!
      fn!

  row: (i) =>
    li id: "#{@id}_#{i}", ->
      coroutine.yield!
      text "row #{i} of #{@id}"
      @badge i

  badge: (i) =>
    coroutine.yield!
    span i

  later: =>
    tag = (=> nobr)!
    -> tag tostring @id
]]

    alone = (cls, id) ->
      co = coroutine.create -> cls(:id, depth: true)\render_to_string!
      local out
      while coroutine.status(co) != "dead"
        out = select 2, assert coroutine.resume co
      out

    interleaved = (cls, count, seed) ->
      renders = for i=1,count
        coroutine.create -> cls(id: "r#{i}", depth: true)\render_to_string!

      outs, remaining = {}, count
      while remaining > 0
        seed = (seed * 1103515245 + 12345) % 2147483648
        pick = math.floor seed / 65536
        i = pick % count + 1
        co = renders[i]
        continue if coroutine.status(co) == "dead"
        for step=1,pick % 3 + 1
          out = select 2, assert coroutine.resume co
          if coroutine.status(co) == "dead"
            outs[i] = out
            remaining -= 1
            break
      outs

    plain = load_widget body
    optimized = load_widget body, true

    assert.same alone(plain, "r1"), alone(optimized, "r1")
    assert.truthy alone(optimized, "r1")\find "<li id=\"r1.child_3\">row 3 of r1.child<span>3</span></li>", 1, true

    for cls in *{plain, optimized}
      for seed=1,20
        outs = interleaved cls, 6, seed
        for i=1,6
          assert.same alone(cls, "r#{i}"), outs[i]
