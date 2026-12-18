
import sorted_pairs from require "spec.helpers"

parse = require "moonscript.parse"
compile = require "moonscript.compile"

loadstring = loadstring or load

-- compile a widget body, returning the class and how many calls were lowered
load_widget = (body, optimized) ->
  code = "import Widget from require 'lapis.html'\nclass Test extends Widget\n" .. body
  tree = assert parse.string code

  local count
  if optimized
    optimize = require "lapis.moonscript.widget_optimizer"
    if type(optimized) == "table"
      optimize = optimize.configure optimized

    tree, count = optimize tree

  lua_code = assert compile.tree tree
  assert(loadstring(lua_code))!, count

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
    lowered: 14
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
    lowered: 11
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
    "calls that are left for the builder"
    [[
  content: =>
    opts = { class: "dynamic" }
    div opts, "table from variable"
    div {"array", "content"}
    div class: "x", {"array", "content"}
    img @maybe
    element "custom", "thing"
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

  for {name, body, :props, :lowered} in *cases
    it "has the same output for #{name}", ->
      plain = load_widget body
      optimized, count = load_widget body, true

      expected = plain(props)\render_to_string!
      assert.same expected, optimized(props)\render_to_string!
      assert.same lowered, count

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

  it "doesn't lower names passed to skip", ->
    body = [[
  content: =>
    time "x"
    div "y"
]]
    _G.time = (v) -> "not an element"
    finally -> _G.time = nil

    plain = load_widget body
    optimized, count = load_widget body, skip: {"time"}

    assert.same 1, count
    assert.same "<div>y</div>", plain!\render_to_string!
    assert.same "<div>y</div>", optimized!\render_to_string!

    -- without the option the global is not known about
    unskipped = load_widget body, true
    assert.same "<time>x</time><div>y</div>", unskipped!\render_to_string!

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

  it "ignores classes without a parent", ->
    optimize = require "lapis.moonscript.widget_optimizer"
    tree = assert parse.string "class Thing\n  content: =>\n    div 'x'"
    _, count = optimize tree
    assert.same 0, count
