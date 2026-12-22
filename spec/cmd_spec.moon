-- load these modules while in the project directory, the command tests run in a
-- temporary directory where this checkout isn't on the path
require "lapis.cmd.templates.spec"
require "lapis.cmd.nginx.actions"

nginx = require "lapis.cmd.nginx"

describe "lapis.cmd.nginx", ->
  local snapshot

  before_each ->
    snapshot = assert\snapshot!

    stub(os, "exit").invokes (status) ->
      error "os.exit was called unexpectedly: #{exit_code}"

  after_each ->
    snapshot\revert!

  it "should compile config", ->
    tpl = [[
hello: ${{some_var}}]]

    compiled = nginx.compile_config tpl, { some_var: "what's up" }

    assert.same [[
env LAPIS_ENVIRONMENT;
hello: what's up]], compiled

  it "looks up nested config values with dot syntax", ->
    tpl = [[
nested: ${{outer.inner}}]]

    compiled = nginx.compile_config tpl, { outer: { inner: "value" } }

    assert.same [[
env LAPIS_ENVIRONMENT;
nested: value]], compiled

  it "compies config with variable that doesn't exist", ->
    tpl = [[
hello: ${{oops_var}}]]

    compiled = nginx.compile_config tpl, { some_var: "what's up" }

    assert.same [[
env LAPIS_ENVIRONMENT;
hello: ${{oops_var}}]], compiled

  it "should compile postgres connect string", ->
    tpl = [[
pg-connect: ${{pg postgres}}]]
    compiled = nginx.compile_config tpl, {
      postgres: "postgres://pg_user:user_password@127.0.0.1/my_database"
    }

    assert.same [[
env LAPIS_ENVIRONMENT;
pg-connect: 127.0.0.1 dbname=my_database user=pg_user password=user_password]], compiled


  it "should compile postgres connect table", ->
    tpl = [[
pg-connect: ${{pg postgres}}]]
    compiled = nginx.compile_config tpl, {
      postgres: {
        host: "example.com:1234"
        user: "leafo"
        password: "thepass"
        database: "hello"
      }
    }

    assert.same [[
env LAPIS_ENVIRONMENT;
pg-connect: example.com:1234 dbname=hello user=leafo password=thepass]], compiled

  it "should read environment variable", ->
    unless pcall -> require "posix"
      pending "luaposix is required for cmd.nginx specs"
      return

    posix = require "posix"
    val = "hi there #{os.time!}"
    posix.setenv "LAPIS_COOL", val

    compiled = nginx.compile_config "thing: ${{cool}}"
    assert.same "env LAPIS_ENVIRONMENT;\nthing: #{val}", compiled

  it "should compile etlua config", ->
    tpl = [[
hello: <%- some_var %>]]

    compiled = nginx.compile_etlua_config tpl, { some_var: "what's up" }

    assert.same [[
env LAPIS_ENVIRONMENT;
hello: what's up]], compiled

  it "should read environment variable in etlua config", ->
    unless pcall -> require "posix"
      pending "luaposix is required for cmd.nginx specs"
      return

    posix = require "posix"
    val = "hi there #{os.time!}"
    posix.setenv "LAPIS_COOL", val

    compiled = nginx.compile_etlua_config "thing: <%- cool %>"
    assert.same "env LAPIS_ENVIRONMENT;\nthing: #{val}", compiled

  it "only replaces process when starting in foreground", ->
    util = require "lapis.cmd.util"
    stub util, "replace_process"

    runner = nginx.NginxRunner {
      find_nginx: => "/openresty/nginx"
      prepare_runtime: =>
      exec: =>
    }

    runner\start_nginx!
    runner\start_nginx true, true
    assert.stub(util.replace_process).was_not.called!

    runner\start_nginx false, true
    assert.stub(util.replace_process).was.called 1
    command = util.replace_process.calls[1].vals[1]
    assert.same 1, (command\find "'/openresty/nginx' -p ", 1, true)

  describe "OpenResty path with spaces", ->
    import NginxRunner from nginx
    path = require "lapis.cmd.path"

    local dir, bin, env_path

    write_executable = (fname, content) ->
      path.write_file fname, content
      os.execute "chmod +x '#{path.shell_escape fname}'"

    before_each ->
      dir = os.tmpname!
      os.remove dir
      bin = "#{dir}/it's open resty/nginx/sbin/nginx"
      path.mkdir path.basepath bin

      -- fake nginx that writes its arguments to a file next to it
      write_executable bin, [[#!/bin/sh
case "$1" in
  -v) echo "nginx version: openresty/1.0" >&2 ;;
  -V) echo "configure arguments: --prefix='$FAKE_PREFIX' --with-debug" >&2 ;;
  *) echo "$@" > "$0.args" ;;
esac
]]

      env_path = bin
      getenv = os.getenv
      stub(os, "getenv").invokes (name) ->
        if name == "LAPIS_OPENRESTY"
          env_path
        else
          getenv name

    after_each ->
      os.execute "rm -r '#{path.shell_escape dir}'"

    it "finds binary", ->
      assert.same bin, NginxRunner!\find_nginx!

    it "runs binary to test config and start server", ->
      runner = NginxRunner base_path: "#{dir}/app"

      assert.true runner\test_config!
      assert.same "-t -p #{dir}/app -c nginx.conf.compiled\n", path.read_file "#{bin}.args"

      runner\start_nginx!
      assert.same "-p #{dir}/app -c nginx.conf.compiled\n", path.read_file "#{bin}.args"

    it "finds luajit", ->
      root = "#{dir}/open resty"
      path.mkdir "#{root}/luajit/bin"
      write_executable "#{root}/luajit/bin/luajit", "#!/bin/sh\n"

      content = path.read_file(bin)\gsub "$FAKE_PREFIX", -> "#{root}/nginx"
      path.write_file bin, content

      luajit = assert NginxRunner!\find_luajit!
      assert.same "#{root}/luajit/bin/luajit", luajit

    it "warns once and searches default locations when binary is invalid", ->
      env_path = "#{dir}/missing nginx"
      warnings = {}
      old_stderr = io.stderr
      io.stderr = write: (msg) => table.insert warnings, msg

      runner = NginxRunner nginx_bins: {}
      first, second = runner\find_nginx!, runner\find_nginx!
      io.stderr = old_stderr

      assert.nil first
      assert.nil second
      assert.same {
        "WARNING: LAPIS_OPENRESTY is not an OpenResty binary, searching default locations instead: #{env_path}\n"
      }, warnings

describe "lapis.cmd.actions", ->
  import get_command, command_runner, execute from require "lapis.cmd.actions"

  it "builds the command parser", ->
    parser = command_runner\build_parser!
    assert.same {false, "a command is required"}, { parser\pparse {} }

  it "gets built in action", ->
    command = get_command "new"
    assert.same "new", command.name

  it "gets nil for invalid action", ->
    command = get_command "wazzupf2323"
    assert.same nil, command

  it "parses migrate --statement-timeout", ->
    parser = command_runner\build_parser!
    args = assert parser\parse {"migrate", "--statement-timeout", "5s"}
    assert.same "5s", args.statement_timeout

  it "executes help", ->
    local exit_status

    stub(os, "exit").invokes (status) ->
      exit_status = status
      error "os.exit"

    output = {}

    s_print = stub(_G, "print").invokes (...) ->
      table.insert output, table.concat {...}, "\t"

    success, err = pcall -> execute {"help"}
    print\revert!
    os.exit\revert!

    output = table.concat output, "\n"

    assert.falsy success
    assert.truthy err\match "os.exit"
    assert.same 0, exit_status
    assert output\match "Options:"


describe "lapis.cmd.actions.execute", ->
  import join, shell_escape from require "lapis.cmd.path"
  local cmd
  local old_dir, new_dir, old_package_path
  lfs = require "lfs"

  before_each ->
    cmd = require "lapis.cmd.actions"
    -- replace the annotated path with silent one
    cmd.command_runner.path = require "lapis.cmd.path"

    old_dir = lfs.currentdir!

    old_package_path = package.path
    package.path ..= ";#{old_dir}/?.lua"

    new_dir = join old_dir, "spec_tmp_app"
    assert lfs.mkdir new_dir
    assert lfs.chdir new_dir

  after_each ->
    package.path = old_package_path
    assert lfs.chdir old_dir
    os.execute "rm -r '#{shell_escape new_dir}'"

  list_files = (dir, accum={}, prefix="") ->
    for f in lfs.dir dir
      continue if f\match "^%.*$"
      relative_name = join prefix, f
      if "directory" == lfs.attributes relative_name, "mode"
        list_files join(dir, f), accum, relative_name
      else
        table.insert accum, relative_name

    accum

  assert_files = (files) ->
    have_files = list_files lfs.currentdir!
    table.sort files
    table.sort have_files
    assert.same files, have_files

  describe "debug", ->
    it "gets default environment with no overrides", ->
      res = cmd.execute { "debug" }
      assert.same "test", res.environment

    it "environment with --environment", ->
      res = cmd.execute { "debug", "--environment", "cool" }
      assert.same "cool", res.environment

      res = cmd.execute { "--environment", "cool", "debug" }
      assert.same "cool", res.environment

    it "environment with arg", ->
      res = cmd.execute { "debug", "wow" }
      assert.same "wow", res.environment

    it "fails with double env", ->
      expected = "You tried to set the environment twice. Use either --environment or the environment argument, not both"
      success, err = pcall -> cmd.execute { "--environment=umm", "debug", "wow" }

      assert.falsy success
      assert.truthy err\find expected, 1, true

  describe "new", ->
    before_each ->
      stub(require("lapis.cmd.nginx"), "find_nginx").returns true

    it "lapis new", ->
      cmd.execute { "new" }

      assert_files {
        "app.lua", "config.lua", "mime.types", "models.lua", "nginx.conf"
      }

    it "lapis new --moonscript", ->
      cmd.execute { "new", "--moonscript" }

      assert_files {
        "app.moon", "config.moon", "mime.types", "models.moon", "nginx.conf"
      }

    it "fails if files already exist", ->
      cmd.execute { "new" }
      assert.has_error ->
        cmd.execute { "new" }

    it "lapis new --cqueues", ->
      -- --forsce to bypass the module dependency check
      cmd.execute { "new", "--cqueues", "--force" }
      assert_files { "app.lua", "config.lua", "models.lua" }

    it "lapis new --etlua-config", ->
      cmd.execute { "new", "--etlua-config" }

      assert_files {
        "app.lua", "config.lua", "mime.types", "models.lua", "nginx.conf.etlua"
      }

    it "lapis new --tup", ->
      cmd.execute { "new", "--tup" }
      assert_files {
        "app.lua", "config.lua", "mime.types", "models.lua", "nginx.conf", "Tupfile", "Tuprules.tup"
      }

    it "lapis new --git", ->
      cmd.execute { "new", "--git" }
      assert_files {
        "app.lua", "config.lua", "mime.types", "models.lua", "nginx.conf", ".gitignore"
      }

  describe "build", ->
    it "lapis build", ->
      cmd.execute { "new" }
      cmd.execute { "build" }

      assert_files {
        "app.lua", "config.lua", "mime.types", "models.lua", "nginx.conf", "nginx.conf.compiled"
      }

  describe "replace_process option", ->
    local snapshot, old_version

    before_each ->
      snapshot = assert\snapshot!
      old_version = _G._VERSION
      _G._VERSION = "Lua 5.1"

      stub(nginx, "find_nginx").returns "/openresty/nginx"
      stub nginx, "write_config_for"
      stub nginx, "start_nginx"
      stub(nginx, "find_luajit").returns "/openresty/luajit/bin/luajit", "/openresty/"
      stub(os, "execute").returns 0

    after_each ->
      snapshot\revert!
      _G._VERSION = old_version

    it "only lets server replace process when option is set", ->
      cmd.execute { "server" }
      assert.stub(nginx.start_nginx).was.called_with false, nil

      cmd.execute { "server" }, replace_process: true
      assert.stub(nginx.start_nginx).was.called_with false, true

    it "only lets simulate --luajit replace process when option is set", ->
      util = require "lapis.cmd.util"
      stub util, "replace_process"

      cmd.execute { "simulate", "--luajit", "/" }
      assert.stub(util.replace_process).was_not.called!

      cmd.execute { "simulate", "--luajit", "/" }, replace_process: true
      assert.stub(util.replace_process).was.called 1

    it "doesn't pass option to nested commands", ->
      command = cmd.get_command "debug"
      old_action = command[1]
      command[1] = => @execute { "server" }
      cmd.execute { "debug" }, replace_process: true
      command[1] = old_action

      assert.stub(nginx.start_nginx).was.called 1
      assert.stub(nginx.start_nginx).was.called_with false, nil

  describe "simulate --luajit", ->
    local snapshot, old_version

    before_each ->
      snapshot = assert\snapshot!
      old_version = _G._VERSION

    after_each ->
      snapshot\revert!
      _G._VERSION = old_version

    -- run the generated command, returning everything it writes
    run_command = (luajit, root, args) ->
      handle = io.popen cmd.command_runner\build_luajit_command(luajit, root, args) .. " 2>&1"
      with handle\read "*a"
        handle\close!

    it "runs original arguments in child process without applying --dir", ->
      _G._VERSION = "Lua 5.1"
      stub(nginx, "find_luajit").returns "/openresty/luajit/bin/luajit", "/openresty/"
      stub(os, "execute").returns 0

      cmd.execute { "--dir", "some_dir", "simulate", "--luajit", "/it's" }

      assert.stub(os.execute).was.called 1
      command = os.execute.calls[1].vals[1]

      assert.same 1, (command\find "'/openresty/luajit/bin/luajit' -e '", 1, true)
      assert.truthy command\find 'package.path = "/openresty/site/lualib/?.ljbc;', 1, true
      assert.truthy command\find ";/openresty/site/lualib/?.lua;/openresty/site/lualib/?/init.lua;/openresty/lualib/?.lua;/openresty/lualib/?/init.lua;", 1, true
      assert.truthy command\find 'package.cpath = "/openresty/site/lualib/?.so;/openresty/lualib/?.so;', 1, true
      assert.truthy command\find 'package.loaded["lapis.cmd.luajit_child"] = true', 1, true
      assert.truthy command\find [[execute({"--dir", "some_dir", "simulate", "--luajit", "/it'\''s"})]], 1, true

    it "fails when child process fails", ->
      _G._VERSION = "Lua 5.1"
      stub(nginx, "find_luajit").returns "/openresty/luajit/bin/luajit", "/openresty/"
      stub(os, "execute").returns 256

      assert.has_error (-> cmd.execute { "simulate", "--luajit", "/" }), "LuaJIT process failed"

    it "reports status when child process crashes", ->
      _G._VERSION = "Lua 5.1"
      stub(nginx, "find_luajit").returns "/openresty/luajit/bin/luajit", "/openresty/"

      stub(os, "execute").returns 139
      assert.has_error (-> cmd.execute { "simulate", "--luajit", "/" }), "Aborting: LuaJIT process crashed or could not be started (status 139)"

      os.execute\revert!
      stub(os, "execute").returns nil, "signal", 11
      assert.has_error (-> cmd.execute { "simulate", "--luajit", "/" }), "Aborting: LuaJIT process crashed or could not be started (signal 11)"

    it "fails when LuaJIT can't be found", ->
      _G._VERSION = "Lua 5.1"
      stub(nginx, "find_luajit").returns nil, "can't find LuaJIT"
      stub os, "execute"

      assert.has_error (-> cmd.execute { "simulate", "--luajit", "/" }), "Aborting: can't find LuaJIT"
      assert.stub(os.execute).was_not.called!

    it "fails when running with incompatible Lua version", ->
      _G._VERSION = "Lua 5.3"
      stub os, "execute"

      success, err = pcall -> cmd.execute { "simulate", "--luajit", "/" }
      assert.falsy success
      assert.truthy err\find "currently running Lua 5.3", 1, true
      assert.stub(os.execute).was_not.called!

    it "runs request with OpenResty's LuaJIT", ->
      return pending "requires Lua 5.1" unless _VERSION == "Lua 5.1"

      luajit, root = nginx.find_luajit!
      return pending "requires OpenResty: #{root}" unless luajit

      cmd.command_runner.path.write_file "app.lua", [[
        local lapis = require("lapis")
        local app = lapis.Application()
        app:match("/", function(self)
          return { layout = false, "version:" .. jit.version .. " param:" .. self.params.name }
        end)
        return app
      ]]

      cmd.command_runner.path.write_file "config.lua", [[
        require("lapis.config")("development", { server = "nginx" })
      ]]

      -- the child process should load lapis from this checkout
      package.path = "#{old_dir}/?.lua;#{package.path}"

      output = run_command luajit, root, { "simulate", "--luajit", "/?name=it's" }
      assert.truthy output\find("version:LuaJIT", 1, true), output
      assert.truthy output\find("param:it's", 1, true), output

  describe "generate", ->
    it "lapis generate model things", ->
      cmd.execute { "generate", "model", "things" }
      assert_files { "models/things.lua" }

    it "lapis generate model --moonscript things", ->
      cmd.execute { "generate", "model", "things", "--moonscript" }
      assert_files { "models/things.moon" }

    it "lapis generate spec models.things", ->
      cmd.execute { "generate", "spec", "models.things" }
      assert_files { "spec/models/things_spec.lua" }

    it "lapis generate spec models.things --moonscript", ->
      cmd.execute { "generate", "spec", "models.things", "--moonscript" }
      assert_files { "spec/models/things_spec.moon" }

    describe "generated spec files run", ->
      -- runs the top level of the generated file, which loads its
      -- dependencies, with a describe that doesn't run the tests
      import read_file from require "lapis.cmd.path"
      import setfenv from require "lapis.util.fenv"

      run_generated = (code) ->
        env = setmetatable { describe: -> }, __index: _G
        fn = assert (loadstring or load) code
        setfenv fn, env

        -- model specs load the app's models module, which doesn't exist here
        old_models = package.loaded.models
        package.loaded.models = setmetatable {}, __index: -> {}
        ok, err = pcall fn
        package.loaded.models = old_models
        assert ok, err

      for spec_type in *{"models", "applications", "helpers"}
        it "#{spec_type} in lua", ->
          cmd.execute { "generate", "spec", "#{spec_type}.things", "--type", spec_type, "--lua" }
          run_generated read_file "spec/#{spec_type}/things_spec.lua"

        it "#{spec_type} in moonscript", ->
          cmd.execute { "generate", "spec", "#{spec_type}.things", "--type", spec_type, "--moonscript" }
          moonscript = require "moonscript.base"
          run_generated assert moonscript.to_lua read_file "spec/#{spec_type}/things_spec.moon"

    it "lapis generate migration in lua", ->
      cmd.execute { "generate", "migration", "--lua" }
      cmd.execute { "generate", "migration", "--lua" } -- appends a new migration
      assert_files { "migrations.lua" }

      -- load the file to ensure it's valid Lua syntax
      assert loadfile("migrations.lua")

    it "lapis generate migration in lua", ->
      cmd.execute { "generate", "migration", "--moon" }
      cmd.execute { "generate", "migration", "--moon" } -- appends a new migration
      assert_files { "migrations.moon" }

      -- load file to ensure it's valid moonscript -> lua syntax
      assert require("moonscript.base").loadfile "migrations.moon"

    it "lapis generate rockspec", ->
      cmd.execute { "generate", "rockspec" }
      cmd.execute { "generate", "rockspec", "--moon", "--sqlite", "--version-name=dev-2", "--app-name=lapis-thing" }

      assert_files {
        "lapis-thing-dev-2.rockspec"
        "spec-tmp-app-dev-1.rockspec"
      }

      -- verify that they are valid lua
      assert loadfile("lapis-thing-dev-2.rockspec")
      assert loadfile("spec-tmp-app-dev-1.rockspec")

describe "lapis.cmd.util", ->
  describe "replace_process", ->
    import replace_process from require "lapis.cmd.util"
    import shell_escape from require "lapis.cmd.path"

    it "doesn't replace the test suite", ->
      assert.same {nil, "can't replace process in test suite"}, { replace_process "true" }

    -- the path of the interpreter running the test suite
    current_interpreter = ->
      idx = 0
      while arg[idx - 1]
        idx -= 1
      arg[idx]

    -- run code in a new process
    -- setup: shell commands to run before starting the interpreter
    run_lua = (code, setup="", interpreter=current_interpreter!) ->
      code = table.concat {
        -- load lapis from this checkout ahead of any installed version
        ("package.path = %q")\format "./?.lua;#{package.path}"
        ("package.cpath = %q")\format package.cpath
        code
      }, " "

      -- the interpreter is located first since setup may change PATH
      command = "lua_bin=$(command -v '#{shell_escape interpreter}'); unset LAPIS_NO_EXEC; #{setup} exec \"$lua_bin\" -e '#{shell_escape code}'"
      handle = io.popen "/bin/sh -c '#{shell_escape command}' 2>&1; echo $?"
      with handle\read "*a"
        handle\close!

    can_replace = jit or pcall require, "posix.unistd"

    it "skips process replacement without warning when LAPIS_NO_EXEC=1", ->
      output = run_lua [[
        local _, err = require("lapis.cmd.util").replace_process("echo replaced")
        print(err)
      ]], "export LAPIS_NO_EXEC=1;"

      assert.same "process replacement disabled by LAPIS_NO_EXEC\n0\n", output

    it "runs command with same process id and exit status", ->
      return pending "requires LuaJIT or luaposix" unless can_replace

      output = run_lua [[
        io.write("buffered ")
        require("lapis.cmd.util").replace_process("sh -c 'echo $$; exit 7'")
        print("not replaced")
      ]], "echo $$;"

      before, after, status = output\match "^(%d+)\nbuffered (%d+)\n(%d+)\n$"
      assert.truthy before, output
      assert.same before, after
      assert.same "7", status

    it "runs command when shell isn't in PATH", ->
      return pending "requires LuaJIT or luaposix" unless can_replace

      output = run_lua [[
        require("lapis.cmd.util").replace_process("/bin/echo replaced")
        print("not replaced")
      ]], "PATH=/missing;"

      assert.same "replaced\n0\n", output

    it "runs command when execvp is already declared with other types", ->
      luajit = if jit
        current_interpreter!
      elseif _VERSION == "Lua 5.1"
        (nginx.find_luajit!)

      return pending "requires LuaJIT" unless luajit

      output = run_lua [[
        require("ffi").cdef("int execvp(const char *file, const char **argv);")
        package.preload["posix.unistd"] = function() error("not available") end
        require("lapis.cmd.util").replace_process("echo replaced")
        print("not replaced")
      ]], nil, luajit

      assert.same "replaced\n0\n", output

    it "warns when process can't be replaced", ->
      return pending "requires LuaJIT or luaposix" unless can_replace

      -- the command is too large to be passed as an argument
      output = run_lua [[
        local _, err = require("lapis.cmd.util").replace_process("echo " .. ("x"):rep(5000000))
        print("error: " .. err)
      ]]

      warning, err = output\match "^WARNING: Failed to replace the lapis process, .-%((.*)%)\nerror: (.-)\n0\n$"
      assert.truthy warning, output
      assert.same warning, err

    it "doesn't warn when replacing process is not supported", ->
      output = run_lua [[
        jit = nil
        package.preload["posix.unistd"] = function() error("not available") end
        print(select(2, require("lapis.cmd.util").replace_process("echo replaced")))
      ]]

      assert.same "LuaJIT or luaposix is required to replace process\n0\n", output

  it "columnizes", ->
    import columnize from require "lapis.cmd.util"

    columnize {
      {"hello", "here is some info"}
      {"what is going on", "this is going to be a lot of text so it wraps around the end"}
      {"this is something", "not so much here"}
      {"else", "yeah yeah yeah not so much okay goodbye"}
    }

  it "parses flags", ->
    import parse_flags from require "lapis.cmd.util"
    flags, args = parse_flags { "hello", "--world", "-h=1", "yeah" }

    assert.same {
      h: "1"
      world: true
    }, flags

    assert.same {
      "hello"
      "yeah"
    }, args

    flags, args = parse_flags { "new", "dad" }
    assert.same {}, flags
    assert.same {
      "new"
      "dad"
    }, args
