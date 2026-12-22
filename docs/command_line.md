{
  title: "Command Line Interface"
}
# Command Line Interface

A `lapis` command is installed into your system when Lapis is installed with
LuaRocks. Run `lapis` in your terminal without any arguments to get a summary
of what it can do, along with information about the installation, eg.

    Usage: lapis [-h] [--environment <name>] [--config-module <name>]
           [--dir <dir>] [--trace] <command> ...

    Control & create web applications written with Lapis
    Lapis: 1.19.0
    Default environment: development
    OpenResty: /usr/local/openresty/nginx/sbin/nginx
    cqueues: 20200726 lua-http: 0.4

    Options:
       -h, --help            Show this help message and exit.
       --environment <name>  Override the environment name
       --config-module <name>
                             Override module name to require configuration from (default: config)
       --dir <dir>           Set the working directory for lapis command (requires luafilesystem)
       --trace               Show full error trace if lapis command fails

    Commands:
       help                  Show help for commands.
       new                   Create a new Lapis project in the current directory
       server, serve         Start the server from the current directory
       build                 Rebuild configuration and send a reload signal to running server (server: nginx)
       term                  Sends TERM signal to shut down a running server (server: nginx)
       exec, execute         Execute Lua on the server (server: nginx)
       migrate               Run any outstanding migrations
       generate              Generates a new file in the current directory from template
       simulate              Execute a mock HTTP request to your application code without any server involved


Note that some commands are only available for certain server types, eg. `lapis
term` is only available for OpenResty/nginx.

Libraries can add their own commands to `lapis` by providing a module named
`lapis.cmd.actions.{command_name}`. For example, installing
[lapis-annotate](https://github.com/leafo/lapis-annotate) adds a `lapis
annotate` command. Installed commands are listed in the help output.

To learn more about a command you can type `lapis help COMMAND`, eg. `lapis
help migrate`.

## Default Environment

Lapis will load your Application's configuration for an environment before
executing a command. The default environment name on the command line is `development`
unless otherwise overwritten.

You can confirm what the default environment is by running `lapis help`.

You are free to use any environment name you want. You can change the
environment in a few different ways:

* Using the `--environment` flag on the `lapis` command will set the environment for the duration of the command
* For convenience, some commands can also take the environment as an argument after the command name, eg `lapis server production` (This will have the same effect as using `--environment`)
* Creating a `lapis_environment.lua` file in your working directory that returns a string will allow you to change the default environment to whatever is returned
* Setting the `LAPIS_ENVIRONMENT` environment variable will change the default environment

Learn more about environments on the [Configuration](configuration.html) guide.

## Command Reference

### `lapis new`

    Usage: lapis new ([--nginx] | [--cqueues]) ([--lua] | [--moonscript])
           [-h] [--etlua-config] [--git] [--tup] [--rockspec] [--force]

    Create a new Lapis project in the current directory

    Options:
       -h, --help            Show this help message and exit.
       --nginx               Generate config for nginx server (default)
       --cqueues             Generate config for cqueues server
       --lua                 Generate app template file in Lua (default)
       --moonscript, --moon  Generate app template file in MoonScript
       --etlua-config        Use etlua for templated configuration files (eg. nginx.conf)
       --git                 Generate default .gitignore file
       --tup                 Generate default Tupfile
       --rockspec            Generate a rockspec file for managing dependencies
       --force               Bypass errors when detecting functional server environment


The `new` command will create a blank Lapis project in the current directory by
writing some starter files. Note that it is not necessary to use `lapis new` to
create a new Lapis project, but it can help you get started more quickly.

By default it creates the following files for an OpenResty server:

* `config.lua`
* `nginx.conf`
* `mime.types`
* `app.lua`
* `models.lua`

When using `--cqueues`, the `nginx.conf` and `mime.types` files are not
created.

> Use the `--moonscript` flag to generate a blank MoonScript based app

The generated files are only starting points, you are encouraged to read, and
customize them.

The `--rockspec` flag can be used to generate a blank rockspec for managing
your app's dependencies. If you need to configure the rockspec file then you
can instead use `lapis generate rockspec` after creating your app.

### `lapis server`

```bash
$ lapis server [environment]
```

This command starts the configured webserver for your app under the specified
environment. This command will first read your configuration file to determine
the server type for the environment, then it will attempt to start your
application using the entry point for the app.

#### OpenResty Server

The default configuration utilizes OpenResty as the webserver. The `server`
command first builds the config, ensures logs exist, then starts the nginx
binary with the local `nginx.conf` file.

Lapis ensures that it runs a version of Nginx that is OpenResty. It will search
`$PATH` and any common OpenResty installation directories to find the correct
binary.

Lapis searches the following directories for a binary named `nginx` or
`openresty`:

    "/opt/openresty/nginx/sbin/"
    "/usr/local/openresty/nginx/sbin/"
    "/usr/local/opt/openresty/bin/"
    "/usr/sbin/"
    ""

If you need to manually specify the location of the OpenResty binary you can do
so with the `LAPIS_OPENRESTY` environment variable:

    LAPIS_OPENRESTY=/home/leafo/bin/openresty lapis server

After finding the correct binary it will run a command similar to this to start
the server (where `nginx` is the path to the located OpenResty installation):

```bash
$ nginx -p "$(pwd)"/ -c "nginx.conf.compiled"
```

If Lapis is running with LuaJIT, or the `luaposix` module is installed, then the
`lapis` process is replaced by nginx, and signals sent to it go directly to
nginx. Otherwise nginx runs as a child process, and it will keep running if only
the `lapis` process is stopped. Install `luaposix` if you use `lapis server` as
the main process of a container, or with a process supervisor that only signals
the process it started:

```bash
$ luarocks install luaposix
```

Set `LAPIS_NO_EXEC=1` to keep `lapis` running as the parent process and
start nginx as a child, even when process replacement is available.

#### Cqueues Server

When using Cqueues & lua-http, no additional processes are created. Your server
is started directly inside of the Lapis command. After reading the
configuration it will load the application module to serve, which is `app` by
default. The module can be changed with the `default_app_module` [configuration
value](configuration.html#built-in-configuration).

### `lapis migrate`

    Usage: lapis migrate [-h] [--migrations-module <module>]
           [--statement-timeout <timeout>] [--dry-run] [<environment>]
           [--transaction [{global,individual}]]

    Run any outstanding migrations

    Arguments:
       environment

    Options:
       -h, --help            Show this help message and exit.
       --migrations-module <module>
                             Module to load for migrations (default: migrations)
       --statement-timeout <timeout>
                             Set Postgres statement_timeout before migrating to
                             abort slow queries (eg. 5000 or '5s'). Postgres only
       --dry-run             Immediately roll back after applying migrations. Forces migrations to run in a transaction
       --transaction [{global,individual}]


This will run any outstanding migrations. The migrations table will be created
if it does not exist yet. A database must be configured in the environment for
this command to work.

This command expects a `migrations` module as described in [Running
Migrations](database.html#database-migrations/running-migrations). The module
loaded can be overwritten with the `--migrations-module` flag.

It executes on the server approximately this code:

$dual_code{
moon = [[
import run_migrations from require "lapis.db.migrations"
run_migrations require "migrations"
]],
lua = [[
local migrations = require("migrations")
require("lapis.db.migrations").run_migrations(migrations)
]]
}

You can instruct the migrations to be run in a transaction by providing the
`--transaction` flag.

To wrap each individual migration in a transaction use:
`--transaction=individual`

The `--dry-run` flag runs the migrations inside of a transaction that is rolled
back instead of committed, so you can check that pending migrations run
without errors before applying them.

Some statements can't run inside of a transaction, like Postgres's `CREATE
INDEX CONCURRENTLY`. Wrap a migration with `no_transaction` to always run it
outside of one. In `global` mode the open transaction is committed before the
migration runs and a new one is started after it. A dry run stops before any
`no_transaction` migration, since it can't be rolled back.

$dual_code{
moon = [[
import no_transaction from require "lapis.db.migrations"

{
  [1790452452]: no_transaction =>
    db.query "create index concurrently games_title_idx on games (title)"
}
]],
lua = [[
local no_transaction = require("lapis.db.migrations").no_transaction

return {
  [1790452452] = no_transaction(function()
    db.query("create index concurrently games_title_idx on games (title)")
  end)
}
]]
}

When running against Postgres you can pass `--statement-timeout` to set the
[`statement_timeout`](https://www.postgresql.org/docs/current/runtime-config-client.html#GUC-STATEMENT-TIMEOUT)
before the migrations run. Any query that exceeds the timeout is aborted, which
lets you cancel a runaway migration instead of waiting for it indefinitely. The
value is passed directly to Postgres, so it accepts a number of milliseconds
(eg. `--statement-timeout=5000`) or a string with units (eg.
`--statement-timeout=5s`). This flag is only supported on Postgres; using it
with another backend is an error.


### `lapis build`

```bash
$ lapis build [environment] [--test-config]
```

> This command is only available for OpenResty

Rebuilds the config. If the server is currently running then a `HUP` signal
will be sent to it. This causes the configuration to be reloaded. By default
Nginx does not see changes to the config file while it is running. By executing
`lapis build` you will tell Nginx to reload the config without having to
restart the server.

As a side effect all the Nginx workers are restarted, so your application code
is also reloaded.

This is the best approach when deploying a new version of your code to
production. You'll be able to reload everything without dropping any requests.

You can read more in the [Nginx manual](https://nginx.org/en/docs/control.html#reconfiguration).

#### Config validation

Before reloading a running server, `lapis build` validates the freshly compiled
config by running `nginx -t` on it. If the config is invalid the command prints
Nginx's error output and aborts **without** sending the `HUP` signal, leaving
your running server untouched on its previous, working config.

This guards against a subtle failure mode: when Nginx receives a `HUP` with a
broken config it logs the error to its `error.log` and keeps running the old
workers with the *old* config. Without this check a bad `lapis build` would
appear to succeed while silently failing to apply your changes.

The validation only runs when there is a server to reload. If no server is
running, the config is rebuilt without testing (any error will surface the next
time you start the server). Pass `--test-config` to force the `nginx -t` check
even when no server is running, which is useful as a pre-flight check before
deploying:

```bash
$ lapis build --test-config
```

### `lapis term`

> This command is only available for OpenResty

This will shut down a running server. This is useful if you've instructed Lapis
to start Nginx as a daemon. If you are running the server in the foreground you
can stop it using Ctrl-C.

It works by sending a TERM signal to the Nginx master process.

### `lapis exec`

    Usage: lapis exec [--lua] [-h] <code>

    Execute Lua on the server (server: nginx)

> This command is only available for OpenResty

Executes a string of Lua code inside of the running server, and prints any
output. `print` is redirected to the output of the command. If the server is
not running then a temporary one is started for the duration of the command.
Pass `-` as the code to read it from stdin.

This is useful for inspecting the state of a running server, eg. reading from a
shared dictionary:

```bash
$ lapis exec 'print(ngx.shared.page_cache:get("hello"))'
```

### `lapis simulate`

    Usage: lapis simulate [-h] [--app-module <app_module>]
           [--helper <helper>] [--luajit]
           [--method {GET,POST,PUT,DELETE,OPTIONS,HEAD,PATCH}]
           [--body <body>] [--form <form>] [--header <header>]
           [--host <host>] [--scheme <scheme>] [--json] [--csrf]
           [--print-headers] [--print-json] <path>

    Execute a mock HTTP request to your application code without any server involved

    Arguments:
       path                  Path to request, may include query parameters (eg. /)

    Request control:
       --method {GET,POST,PUT,DELETE,OPTIONS,HEAD,PATCH}
                             HTTP method (default: GET)
       --body <body>         Body of request, - for stdin
       --form <form>,        Set method to POST if unset, content type to application/x-www-form-urlencoded, and body to value of this option
           -F <form>
       --header <header>,    Append an input header, can be used multiple times (can overwrite set headers from other options
             -H <header>
       --host <host>         Set the host header of request
       --scheme <scheme>     Override default scheme (eg. https, http)
       --json                Set accept header to application/json
       --csrf                Set generated CSRF header and parameter for form requests

    Display options:
       --print-headers       Print only the headers as JSON
       --print-json          Print the entire response as JSON

    Other options:
       -h, --help            Show this help message and exit.
       --app-module <app_module>,
        --app-class <app_module>
                             Override default app module name
       --helper <helper>     Module name to require before loading app
       --luajit              Run with the LuaJIT bundled with OpenResty instead of the current Lua



Examples:

```bash
# Request the root page with a GET request
lapis simulate /

# Request the login page with form data in a POST request, output response as JSON
lapis simulate /login --csrf --print-json -F username=bart -F password=cool

# Request the root page using OpenResty's LuaJIT
lapis simulate --luajit /
```

This command will load up your application in the current Lua run time, stub a
request object, and simulate a HTTP request to your application. (The request
is stubbed as if requested through the OpenResty server)

Use `--luajit` to run the command with the LuaJIT that is bundled with
OpenResty, so that your code runs with the same Lua implementation that it uses
on the server. Modules that ship with OpenResty, like `cjson`, are loaded ahead
of other installed versions. The `ngx` object is still a stub, so libraries that
need the real one, like `resty.core` and `resty.lock`, are not available. This
option requires Lapis to be installed for Lua 5.1 or LuaJIT. LuaJIT is located
from the OpenResty installation, which can be set with the `LAPIS_OPENRESTY`
environment variable. Set `LAPIS_NO_EXEC=1` to run LuaJIT as a child process
instead of replacing the `lapis` process.

This command will execute the request in either the default environment or the
specified one. This is important to note if your request makes changes to the
database. The simulate command **does not** run in the *test* environment
unless explicitly specified.

By default the command will print information about the response, like the
status code and headers, to *stderr*, and the response body to *stdout*. The
output can be configured with flags like `--print-json` or `--print-headers`

When using the `--print-json` format option, if a session is set by the
request, it will be decoded into the json object for easy viewing.

### `lapis generate`

    Usage: lapis generate [-h] <template_name> [<args>] ...

    Generates a new file in the current directory from template

    Arguments:
       template_name         Which template to load (eg. model, flow, spec)
       template_args         Template arguments

    Options:
       -h, --help            Show this help message and exit.


The `generate` command can be used to create files in the current directory
based on templates that lapis includes. This can help simplify setting up an
initial app. The `lapis new` command internally calls a series of generators to
create the initial project.

The following generators are available. Run `lapis generate NAME --help` to see
the options for each:

* `application` -- An empty application module
* `config` -- A configuration module
* `model` -- An empty [model](models.html) in the `models` directory, eg. `lapis generate model users`
* `flow` -- An empty [flow](flows.html) in the `flows` directory, eg. `lapis generate flow edit_post`
* `migration` -- Adds a new migration to the migrations module
* `rockspec` -- A LuaRocks rockspec file for the app's dependencies

The generators will create MoonScript files if a `config.moon` file exists in
the current directory, otherwise Lua files are created. This can be overridden
with `--lua` or `--moonscript`.

If a module named `generators.{name}` exists in your project then it will be
used in place of the built-in generator of the same name, letting you
customize the templates. To preview what a generator will create without
writing any files, set the `LAPIS_GENERATE_STDOUT` environment variable:

```bash
$ LAPIS_GENERATE_STDOUT=1 lapis generate model users
```

#### `lapis generate rockspec`

Creates a LuaRocks rockspec file that can be used to manage the dependencies of the app.

    Usage: lapis generate rockspec [-h] [--app-name <app_name>]
           [--version-name <version_name>] [--cqueues] [--moonscript]
           [--sqlite] [--postgresql] [--mysql]

    Generate a LuaRocks rockspec file for managing dependencies

    Dependencies:
       --cqueues             Include dependencies for cqueues server support
       --moonscript, --moon  Include MoonScript as dependency
       --sqlite              Include SQLite dependencies
       --postgresql, --postgres
                             Include PostgreSQL dependencies
       --mysql               Include MySQL dependency

    Other options:
       -h, --help            Show this help message and exit.
       --app-name <app_name> The name of the app to use for the rockspec. Defaults to name of current directory
       --version-name <version_name>
                             Version of rockspec file to generate (default: dev-1)


As an example, to set up your app for using sqlite and MoonScript, you might run:

```bash
$ lapis generate rockspec --moonscript --sqlite
```

This will create a new `.rockspec` file in the current directory, named after
the current directory. (You can change the name of the rockspec with `--app-name`)

You can then use LuaRocks to install the necessary dependencies, something like:

```bash
$ luarocks --local --lua-version=5.1 build --only-deps
```

If desired, you can lock your dependencies by version for the current project
by running something like:

```bash
$ luarocks --local --lua-version=5.1 build --only-deps --pin
```

> When pinning dependencies, a luarocks.lock file is created in the current
> directory. This should be checked into the repository. [Learn more about
> pinning versions with
> LuaRocks](https://github.com/luarocks/luarocks/blob/main/docs/pinning_versions_with_a_lock_file.md)


#### `lapis generate migration`

    Usage: lapis generate migration ([--lua] | [--moonscript]) [-h]
           [--counter {timestamp,increment}]
           [--migrations-module <migrations_module>]

    Generate a migrations file if necessary, and append a new migration to the file

    Options:
       -h, --help            Show this help message and exit.
       --counter {timestamp,increment}
                             Naming convention for new migration (default: timestamp)
       --migrations-module <migrations_module>,
                  --module <migrations_module>
                             The module name of the migrations file (default: migrations)
       --lua                 Force editing/creating Lua file
       --moonscript, --moon  Force editing/creating MoonScript file


If a migrations file does not exist, `lapis generate migration` will create a
new migration file. It will then append a slot for a new migration to the end
of the file. By default, the new migration will be named with a unix timestamp.
