
ngx_stack = require "lapis.spec.stack"
unpack = unpack or table.unpack

describe "nginx.context", ->
  before_each ->
    package.loaded["lapis.nginx.context"] = nil
    ngx_stack.push { ctx: {} }

  after_each ->
    ngx_stack.pop!

  it "should add a callback", ->
    import after_dispatch from require "lapis.nginx.context"
    fn1 = -> 1
    fn2 = -> 1
    
    after_dispatch fn1
    assert.same { after_dispatch: fn1 }, ngx.ctx

    after_dispatch fn2
    assert.same { after_dispatch: {fn1, fn2} }, ngx.ctx
    
  it "should run no callbacks", ->
    import run_after_dispatch from require "lapis.nginx.context"
    run_after_dispatch!

  it "should run one callback", ->
    import run_after_dispatch, after_dispatch from require "lapis.nginx.context"

    local ran
    after_dispatch (a, b) ->
      assert.same "hello", a
      assert.same "world", b
      ran = true

    run_after_dispatch "hello", "world"

    assert.same true, ran

  it "should run multiple callbacks", ->
    import after_dispatch, run_after_dispatch from require "lapis.nginx.context"

    local first, second

    fn1 = (a, b) ->
      assert.same "hello", a
      assert.same "world", b
      first = true

    fn2 = (a, b) ->
      assert.same "hello", a
      assert.same "world", b
      second = true

    after_dispatch fn1
    after_dispatch fn2

    run_after_dispatch "hello", "world"

    assert.same true, first
    assert.same true, second

  it "should prevent adding callbacks while running", ->
    import after_dispatch, run_after_dispatch from require "lapis.nginx.context"

    after_dispatch ->
      -- Try to add another callback while running
      assert.has_error(
        ->
          after_dispatch -> "this should not work"
        "you tried add to after_dispatch while running a callback"
      )

    run_after_dispatch!

  it "allows adding callbacks from another request while one is running", ->
    import after_dispatch, run_after_dispatch from require "lapis.nginx.context"

    local other_ctx
    fn2 = -> 1

    after_dispatch ->
      -- simulate yielding into a different request
      ngx_stack.push { ctx: {} }
      after_dispatch fn2
      other_ctx = ngx.ctx
      ngx_stack.pop!

    run_after_dispatch!

    assert.same { after_dispatch: fn2 }, other_ctx

  it "clears the running flag when a callback throws", ->
    import after_dispatch, run_after_dispatch from require "lapis.nginx.context"

    after_dispatch -> error "callback exploded"

    assert.has_error -> run_after_dispatch!

    fn = -> 1
    after_dispatch fn
    assert.same { after_dispatch: fn }, ngx.ctx

  describe "increment_perf", ->
    it "should increment a new key", ->
      import increment_perf from require "lapis.nginx.context"
      increment_perf "requests", 1
      assert.same { performance: { requests: 1 } }, ngx.ctx

    it "should increment an existing key", ->
      import increment_perf from require "lapis.nginx.context"
      increment_perf "requests", 5
      increment_perf "requests", 3
      assert.same { performance: { requests: 8 } }, ngx.ctx

    it "should handle multiple counters", ->
      import increment_perf from require "lapis.nginx.context"
      increment_perf "requests", 2
      increment_perf "errors", 1
      increment_perf "requests", 3
      assert.same { performance: { requests: 5, errors: 1 } }, ngx.ctx

    it "should handle negative increments", ->
      import increment_perf from require "lapis.nginx.context"
      increment_perf "counter", 10
      increment_perf "counter", -3
      assert.same { performance: { counter: 7 } }, ngx.ctx

    it "should handle zero increments", ->
      import increment_perf from require "lapis.nginx.context"
      increment_perf "counter", 5
      increment_perf "counter", 0
      assert.same { performance: { counter: 5 } }, ngx.ctx

    it "should handle decimal increments", ->
      import increment_perf from require "lapis.nginx.context"
      increment_perf "time", 1.5
      increment_perf "time", 2.3
      assert.same { performance: { time: 3.8 } }, ngx.ctx

  describe "set_perf", ->
    it "should set a new key", ->
      import set_perf from require "lapis.nginx.context"
      set_perf "response_time", 150
      assert.same { performance: { response_time: 150 } }, ngx.ctx

    it "should overwrite an existing key", ->
      import set_perf from require "lapis.nginx.context"
      set_perf "response_time", 100
      set_perf "response_time", 200
      assert.same { performance: { response_time: 200 } }, ngx.ctx

    it "should handle multiple performance keys", ->
      import set_perf from require "lapis.nginx.context"
      set_perf "response_time", 150
      set_perf "memory_usage", 1024
      set_perf "cpu_usage", 0.75
      assert.same { performance: { response_time: 150, memory_usage: 1024, cpu_usage: 0.75 } }, ngx.ctx

    it "should handle other types", ->
      import set_perf from require "lapis.nginx.context"

      set_perf "status", "success"
      set_perf "optional_field", nil
      set_perf "cache_hit", true
      set_perf "error_occurred", false

      assert.same {
        performance: {
          status: "success",
          cache_hit: true
          error_occurred: false
        }
      }, ngx.ctx

  describe "perf functions interaction", ->
    it "should allow set_perf to overwrite increment_perf results", ->
      import increment_perf, set_perf from require "lapis.nginx.context"
      increment_perf "counter", 10
      set_perf "counter", 25
      assert.same { performance: { counter: 25 } }, ngx.ctx

    it "should allow increment_perf to modify set_perf results", ->
      import increment_perf, set_perf from require "lapis.nginx.context"
      set_perf "counter", 20
      increment_perf "counter", 5
      assert.same { performance: { counter: 25 } }, ngx.ctx

describe "lapis.nginx", ->
  describe "params_post", ->
    local original_upload, upload_chunks, headers, post_args

    before_each ->
      upload_chunks = nil
      headers = {}
      post_args = {}

      original_upload = package.loaded["resty.upload"]
      package.loaded["resty.upload"] = {
        new: =>
          return nil, "no multipart body" unless upload_chunks
          idx = 0
          {
            set_timeout: =>
            read: =>
              idx += 1
              unpack upload_chunks[idx]
          }
      }

      ngx_stack.push {
        ctx: {}
        var: {}
        req: {
          get_headers: -> headers
          read_body: ->
          get_post_args: -> post_args
        }
      }

    after_each ->
      ngx_stack.pop!
      package.loaded["resty.upload"] = original_upload

    get_params = (content_type) ->
      headers["content-type"] = content_type
      require("lapis.nginx").build_request!.params_post

    for content_type in *{
      "application/x-www-form-urlencoded"
      "application/x-www-form-urlencoded; charset=UTF-8"
      "Application/X-WWW-Form-Urlencoded"
    }
      it "parses form body for #{content_type}", ->
        post_args = { color: "blue", size: {"1", "2"} }
        assert.same { color: "blue", size: "2" }, get_params content_type

    for content_type in *{
      "multipart/form-data; boundary=abc"
      "Multipart/Form-Data; boundary=abc"
    }
      it "parses multipart body for #{content_type}", ->
        post_args = { wrong: "parser" }
        upload_chunks = {
          {"header", {"Content-Disposition", 'form-data; name="color"'}}
          {"body", "bl"}
          {"body", "ue"}
          {"part_end"}
          {"header", {"Content-Disposition", 'form-data; name="avatar"; filename="me.png"'}}
          {"header", {"Content-Type", "image/png"}}
          {"body", "imagedata"}
          {"part_end"}
          {"eof"}
        }

        assert.same {
          color: "blue"
          avatar: {
            name: "avatar"
            filename: "me.png"
            "content-type": "image/png"
            content: "imagedata"
          }
        }, get_params content_type

    it "returns empty params when multipart body can't be read", ->
      assert.same {}, get_params "multipart/form-data; boundary=abc"

    it "doesn't parse body for other content types", ->
      post_args = { wrong: "parser" }
      upload_chunks = { {"eof"} }

      assert.same {}, get_params "application/json"
      assert.same {}, get_params "applicationxx-www-form-urlencoded"
      assert.same {}, get_params ""
      assert.same {}, get_params nil

    it "doesn't parse body when content type is sent multiple times", ->
      post_args = { wrong: "parser" }
      assert.same {}, get_params {
        "application/x-www-form-urlencoded"
        "application/x-www-form-urlencoded"
      }
