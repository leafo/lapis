
util = require "lapis.util"
json = require "cjson"

unpack = unpack or table.unpack

tests = {
  {
    -> util.parse_query_string "field1=value1&field2=value2&field3=value3"
    {
      {"field1", "value1"}
      {"field2", "value2"}
      {"field3", "value3"}
      field1: "value1"
      field2: "value2"
      field3: "value3"
    }
  }

  {
    -> util.parse_query_string "blahblah"
    {
      { "blahblah"}
      blahblah: true
    }
  }

  {
    -> util.parse_query_string "hello=wo%22rld&thing"
    {
      { "hello", 'wo"rld' }
      { "thing" }
      hello: 'wo"rld'
      thing: true
    }
  }


  {
    -> util.parse_query_string "hello=&thing=123&world="
    {
      {"hello", ""}
      {"thing", "123"}
      {"world", ""}

      hello: ""
      thing: "123"
      world: ""
    }
  }

  {
    -> util.parse_query_string "null"
    {
      {"null"}
      null: true
    }
  }

  -- + is decoded as space, matching ngx.decode_args
  {
    -> util.parse_query_string "q=hello+world&a+b=c&plus=%2B"
    {
      {"q", "hello world"}
      {"a b", "c"}
      {"plus", "+"}
      q: "hello world"
      "a b": "c"
      plus: "+"
    }
  }

  -- values may contain =, parsing continues after them
  {
    -> util.parse_query_string "sig=abc==&page=2&eq=a=b"
    {
      {"sig", "abc=="}
      {"page", "2"}
      {"eq", "a=b"}
      sig: "abc=="
      page: "2"
      eq: "a=b"
    }
  }

  -- empty keys and empty segments are skipped
  {
    -> util.parse_query_string "h&=x&&k="
    {
      {"h"}
      {"k", ""}
      h: true
      k: ""
    }
  }

  {
    -> util.parse_query_string "?a=b"
    {
      {"a", "b"}
      a: "b"
    }
  }

  {
    -> util.parse_query_string ""
    nil
  }

  {
    -> util.parse_query_string "&="
    nil
  }

  {
    -> util.unescape nil
    ""
  }

  {
    -> util.unescape "a+b%2B%2b"
    "a+b++"
  }

  {
    -> util.underscore "ManifestRocks"
    "manifest_rocks"
  }

  {
    -> util.underscore "ABTestPlatform"
    "abtest_platform"
  }

  {
    -> util.underscore "HELLO_WORLD"
    "" -- TODO: fix
  }

  {
    -> util.underscore "whats_up"
    "whats__up" -- TODO: fix
  }

  {
    -> util.underscore "HelloWORLD"
    "hello"
  }

  {
    -> util.camelize "hello"
    "Hello"
  }

  {
    -> util.camelize "world_wide_i_web"
    "WorldWideIWeb"
  }

  {
    -> util.camelize util.underscore "ManifestRocks"
    "ManifestRocks"
  }

  {
    ->
      util.encode_query_string {
        {"dad", "day"}
        "hello[hole]": "wor=ld"
      }

    "dad=day&hello%5Bhole%5D=wor%3Dld"
  }

  -- escape matches the output of ngx.escape_uri
  {
    -> util.escape "Hello, World!"
    "Hello%2C%20World!"
  }

  {
    -> util.escape "~-._!*'()"
    "~-._!*'()"
  }

  {
    -> util.escape "a b&c=d/e?f#g%"
    "a%20b%26c%3Dd%2Fe%3Ff%23g%25"
  }

  {
    -> util.escape "こんにちは"
    "%E3%81%93%E3%82%93%E3%81%AB%E3%81%A1%E3%81%AF"
  }

  {
    -> util.escape 55
    "55"
  }

  {
    -> util.escape nil
    ""
  }

  {
    -> util.escape false
    ""
  }

  {
    -> util.escape true
    "true"
  }

  {
    -> util.unescape util.escape "a b/こ!%"
    "a b/こ!%"
  }

  {
    ->
      util.encode_query_string {
        {"cold", "zone"}
        "hello": true
        "world": false
      }

    "cold=zone&hello"
  }

  {
    ->
      util.encode_query_string {
        "world": false
      }

    ""
  }

  {
    ->
      util.encode_query_string {
        "null": true
      }

    "null"
  }

  { -- stripping invalid types
    ->
      json.decode util.to_json {
        color: "blue"
        data: {
          height: 10
          fn: =>
        }
      }

    {
      color: "blue", data: { height: 10}
    }
  }

  { -- encoding null values
    ->
      util.to_json {
        nothing: json.null
      }

    '{"nothing":null}'
  }

  { -- encoding empty array with array_mt
    ->
      util.to_json {
        items: setmetatable {}, json.array_mt
      }
    '{"items":[]}'
  }

  { -- encoding non-empty array with array_mt
    ->
      util.to_json {
        items: setmetatable {1, 2, 3}, json.array_mt
      }
    '{"items":[1,2,3]}'
  }

  { -- encoding top-level empty array with array_mt
    ->
      util.to_json setmetatable({}, json.array_mt)
    '[]'
  }

  { -- stripping recursive references
    ->
      t = { color: "blue" }
      t.self = t
      t.child = { parent: t, height: 10 }
      json.decode util.to_json t
    {
      color: "blue"
      child: { height: 10 }
    }
  }

  { -- encoding a table used more than once
    ->
      shared = { 1, 2 }
      json.decode util.to_json { a: shared, b: { c: shared } }
    {
      a: { 1, 2 }
      b: { c: { 1, 2 } }
    }
  }

  {
    ->
      util.build_url {
        path: "/test"
        scheme: "http"
        host: "localhost.com"
        port: "8080"
        fragment: "cool_thing"
        query: "dad=days"
      }
    "http://localhost.com:8080/test?dad=days#cool_thing"
  }

  {
    ->
      util.build_url {
        host: "dad.com"
        path: "/test"
        fragment: "cool_thing"
      }
    "//dad.com/test#cool_thing"
  }

  {
    ->
      util.build_url {
        scheme: ""
        host: "leafo.net"
      }
    "//leafo.net"
  }


  {
    -> util.time_ago os.time! - 34234349

    {
      {"years", 1}
      {"days", 31}
      {"hours", 5}
      {"minutes", 32}
      {"seconds", 29}
      years: 1
      days: 31
      hours: 5
      minutes: 32
      seconds: 29
    }
  }

  {
    -> util.time_ago os.time! + 34234349

    {
      {"years", 1}
      {"days", 31}
      {"hours", 5}
      {"minutes", 32}
      {"seconds", 29}
      years: 1
      days: 31
      hours: 5
      minutes: 32
      seconds: 29
    }
  }


  {
    -> util.time_ago_in_words os.time! - 34234349
    "1 year ago"
  }

  {
    -> util.time_ago_in_words os.time! - 34234349, 2
    "1 year, 31 days ago"
  }

  {
    -> util.time_ago_in_words os.time! - 34234349, 10
    "1 year, 31 days, 5 hours, 32 minutes, 29 seconds ago"

  }

  {
    -> util.time_ago_in_words os.time!
    "0 seconds ago"
  }

  {
      -> util.parse_cookie_string "__utma=54729783.634507326.1355638425.1366820216.1367111186.43; __utmc=54729783; __utmz=54729783.1364225235.36.12.utmcsr=t.co|utmccn=(referral)|utmcmd=referral|utmcct=/Q95kO2iEje; __utma=163024063.1111023767.1355638932.1367297108.1367341173.42; __utmb=163024063.1.10.1367341173; __utmc=163024063; __utmz=163024063.1366693549.37.11.utmcsr=t.co|utmccn=(referral)|utmcmd=referral|utmcct=/UYMGwvGJNo"

      {
        __utma: '163024063.1111023767.1355638932.1367297108.1367341173.42'
        __utmz: '163024063.1366693549.37.11.utmcsr=t.co|utmccn=(referral)|utmcmd=referral|utmcct=/UYMGwvGJNo'
        __utmb: '163024063.1.10.1367341173'
        __utmc: '163024063'
      }
  }

  {
    -> util.parse_cookie_string "a=1;b=2;;c=x=y; d=%20z; junk;=empty; e f=g"
    {
      a: "1"
      b: "2"
      c: "x=y"
      d: " z"
      "": "empty"
      "e f": "g"
    }
  }

  {
    -> util.parse_cookie_string "a=1;b"
    { a: "1" }
  }

  {
    -> util.parse_cookie_string nil
    {}
  }

  {
    -> util.slugify "What is going on right now?"
    "what-is-going-on-right-now"
  }

  {
    -> util.slugify "whhaa  $%#$  hooo"
    "whhaa-hooo"
  }

  {
    -> util.slugify "what-about-now"
    "what-about-now"
  }

  {
    -> util.slugify "hello - me"
    "hello-me"
  }

  {
    -> util.slugify "cow _ dogs"
    "cow-dogs"
  }


  {
    -> util.uniquify { "hello", "hello", "world", "another", "world" }
    { "hello", "world", "another" }
  }

  {
    -> util.trim "what the    heck"
    "what the    heck"
  }

  {
    -> util.trim "
      blah blah          "
    "blah blah"
  }

  {
    -> util.trim "   hello#{" "\rep 20000}world "
    "hello#{" "\rep 20000}world"
  }

  {
    -> util.trim_filter {
      "     ", " thing ",
      yes: "    "
      okay: " no   "
    }

    { -- TODO: fix indexing?
      nil, "thing", okay: "no"
    }
  }

  {
    -> util.trim_filter {
      hello: " hi"
      world: " hi"
      yeah: "       "
    }, {"hello", "yeah"}, 0

    { hello: "hi", yeah: 0 }
  }


  {
    ->
      util.key_filter {
        hello: "world"
        foo: "bar"
      }, "hello", "yeah"

    { hello: "world" }
  }

  {
    -> "^%()[12332]+$"\match(util.escape_pattern "^%()[12332]+$") and true
    true
  }

  {
    -> util.escape_pattern "^$()%.[]*+-?a1_ "
    "%^%$%(%)%%%.%[%]%*%+%-%?a1_ "
  }

  {
    -> util.title_case "hello"
    "Hello"
  }

  {
    -> util.title_case "hello world"
    "Hello World"
  }

  {
    -> util.title_case "hello-world"
    "Hello-world"
  }

  {
    -> util.title_case "What my 200 Dollar thing You love to eat"
    "What My 200 Dollar Thing You Love To Eat"
  }

}

describe "lapis.util", ->
  for group in *tests
    it "should match", ->
      input = group[1]!
      if #group > 2
        assert.one_of input, { unpack group, 2 }
      else
        assert.same input, group[2]

  it "should autoload", ->
    package.loaded["things.hello_world"] = "yeah"
    package.loaded["things.cool_thing"] = "cool"

    mod = util.autoload "things"
    assert.equal "yeah", mod.HelloWorld
    assert.equal "cool", mod.cool_thing

    assert.equal nil, mod.not_here
    assert.equal nil, mod.not_here

    assert.equal "cool", mod.cool_thing

  it "should autoload with starting table", ->
    package.loaded["things.hello_world"] = "yeah"
    package.loaded["things.cool_thing"] = "cool"

    mod = util.autoload "things", { dad: "world" }

    assert.equal "yeah", mod.HelloWorld
    assert.equal "cool", mod.cool_thing
    assert.equal "world", mod.dad

  it "should autoload with multiple prefixes", ->
    package.loaded["things.hello_world"] = "yeah"
    package.loaded["things.cool_thing"] = "cool"
    package.loaded["wings.cool_thing"] = "very cool"
    package.loaded["wings.hats"] = "off to you"

    mod = util.autoload "wings", "things"
    assert.equal "off to you", mod.hats
    assert.equal "very cool", mod.CoolThing
    assert.equal "yeah", mod.hello_world
    assert.equal "yeah", mod.HelloWorld

  it "should search only once per prefix when underscore leaves the name unchanged", ->
    searchers = package.searchers or package.loaders
    attempts = {}
    table.insert searchers, 1, (name) ->
      table.insert attempts, name

    mod = util.autoload "things", "wings"
    result = mod.missing
    table.remove searchers, 1

    assert.equal nil, result
    assert.same {"things.missing", "wings.missing"}, attempts

  it "should remember a bounded number of autoload misses", ->
    mod = util.autoload "things"
    assert.equal nil, mod.late_thing

    package.loaded["things.late_thing"] = "late"
    assert.equal nil, mod.late_thing

    for i=1,256
      assert.equal nil, mod["not_here_#{i}"]

    assert.equal "late", mod.late_thing

  it "should singularize words", ->
    words = {
      {"banks", "bank"}
      {"some_children", "some_child"}
      {"BIG-PEOPLE", "BIG-PERSON"}
      {"chemists", "chemist"}
      {"hospitals", "hospital"}
      {"letters", "letter"}

      {"vallys", "vally"}
      {"keys", "key"}

      {"industries", "industry"}
      {"ladies", "lady"}

      {"heroes", "hero"}
      {"torpedoes", "torpedo"}
      {"purchases", "purchase"}
      {"addresses", "address"}
      {"responses", "response"}

      {"statuses", "status"}
      {"object_statuses", "object_status"}
      {"leaves", "leaf"}

      {"BANKS", "BANK"}
      {"INDUSTRIES", "INDUSTRY"}
      {"LADIES", "LADY"}
      {"OBJECT_STATUSES", "OBJECT_STATUS"}

      -- these may never work, since this is supposed to be fallback function
      -- for when specific name is not specified
      -- {"halves", "half"}
      -- {"wives", "wife"}
      -- {"Statuses", "Status"}
    }

    for {plural, single} in *words
      assert.same single, util.singularize plural

  it "parses long cookie string without = in linear time", ->
    start = os.clock!
    assert.same {}, util.parse_cookie_string string.rep "a", 100000
    assert.same {}, util.parse_cookie_string string.rep ";", 100000
    assert.true os.clock! - start < 1

  it "underscores long string without lowercase in linear time", ->
    start = os.clock!
    assert.same "", util.underscore string.rep "A", 100000
    assert.true os.clock! - start < 1

  it "singularizes long string not ending in a word in linear time", ->
    str = string.rep("a", 100000) .. "!"
    start = os.clock!
    assert.same str, util.singularize str
    assert.true os.clock! - start < 1


describe "lapis.util.utf8", ->
  it "matches whitespace", ->
    import whitespace from require "lapis.util.utf8"

    assert.nil whitespace\match "h"
    assert.same 2, whitespace\match " "
    assert.same 2, whitespace\match "\t"
    assert.same 2, whitespace\match "\r"
    assert.same 2, whitespace\match "\n"


    assert.same 3, whitespace\match "\194\133"
    assert.same 4, whitespace\match "\226\128\131"
    assert.same 4, whitespace\match "\225\154\128"

    -- direction markers
    assert.same 4, whitespace\match "\226\128\142"
    assert.same 4, whitespace\match "\226\128\142\t"
    assert.nil whitespace\match "\226\128\142h"

    assert.same 3, whitespace\match "\216\156"
    assert.nil whitespace\match "\216\156f"

  it "counts length", ->
    import string_length from require "lapis.util.utf8"
    assert.same 5, string_length "hello"
    emojis = "💁👌🎍😍"
    assert.same 16, #emojis
    assert.same 4, string_length emojis
    assert.same {nil, "invalid string"}, { string_length "\0\0\0" }
    assert.same 0, string_length ""
    assert.same 1, string_length "\t"

  it "trim utf8 aware", ->
    import trim from require "lapis.util.utf8"

    assert.same "", trim\match ""
    assert.same "hello", trim\match "hello"
    assert.same "hello", trim\match "  \n\rhello \t"

    -- direction marker
    -- TODO: since direction marker counts as character here, it allows
    -- whitespace between through
    assert.same "\226\128\142 hello world?", trim\match " \226\128\142 hello world? \t\226\128\141  "

    -- trim should not allow for denial of service, this should run instantly
    assert.same "hello#{" "\rep 20000}world", trim\match "   hello#{" "\rep 20000}world "

