
_print = if ngx
  print
else
  (...) -> io.stderr\write table.concat({...}, "\t") .. "\n"

set_print = (p) ->
  _print = p

colors = require "ansicolors"
import insert from table

config = require("lapis.config").get!

local *

max_flatten_depth = 5

flatten_params_helper = (params, out = {}, sep= ", ", depth=1)->
  return {"{}"} unless params

  if depth > max_flatten_depth
    insert out, "{ ... }"
    return out

  insert out, "{ "
  for k,v in pairs params
    insert out, tostring k
    insert out, ": "
    switch type v
      when "table"
        flatten_params_helper v, out, sep, depth + 1
      when "string"
        insert out, ("%q")\format v
      else
        insert out, tostring v
    insert out, sep

  -- remove last ", "
  out[#out] = nil if out[#out] == sep

  insert out, " }"
  out

flatten_params = (params) ->
  table.concat flatten_params_helper params

query = do
  log_tpl = colors "%{bright}%{cyan}%s:%{reset} %{magenta}%s"
  log_tpl_time = colors "%{bright}%{cyan}%s:%{reset} %{yellow}(%s) %{magenta}%s"

  force_logging = os.getenv "LAPIS_SHOW_QUERIES"

  (query, duration, prefix="SQL") ->
    unless force_logging
      l = config.logging
      return unless l and l.queries

    if force_logging == "0"
      return

    if duration
      _print log_tpl_time\format prefix, "%.2fms"\format(duration * 1000), query
    else
      _print log_tpl\format prefix, query

db_connection = (db, pgmoon, success, connect_err) ->
  -- this is designed to be overwritten to add logging on new db connections

request = do
  make_tpl = (status_color) ->
    colors "[%{#{status_color}}%s%{reset}] %{bright}%{cyan}%s%{reset} - %s"

  tpl_success = make_tpl "green"
  tpl_error = make_tpl "red"
  tpl_other = make_tpl "yellow"

  (r) ->
    l = config.logging
    return unless l and l.requests

    import req, res from r

    status = if res.statusline
      res.statusline\match " (%d+) "
    else
      res.status or "200"

    status = tostring status
    log_tpl = if status\match "^2"
      tpl_success
    elseif status\match "^5"
      tpl_error
    else
      tpl_other

    cmd = "#{req.method} #{req.request_uri}"
    _print log_tpl\format status, cmd, flatten_params r.url_params

migration = do
  log_tpl = colors("%{bright}%{yellow}Migrating: %{reset}%{green}%s%{reset}")
  (name) -> _print log_tpl\format name

notice = do
  log_tpl = colors("%{bright}%{yellow}Notice: %{reset}%s")
  (msg) -> _print log_tpl\format msg

migration_summary = (count) ->
  noun = if count == 1
    "migration"
  else
    "migrations"

  _print colors("%{bright}%{yellow}Ran%{reset} #{count} %{bright}%{yellow}#{noun}")

start_server = (port, environment_name) ->
  l = config.logging
  return unless l and l.server
  print colors("%{bright}%{yellow}Listening on port #{port}%{reset}")
  if environment_name
    print colors("%{bright}%{yellow}Environment: #{environment_name}%{reset}")

{
  :request
  :query, :db_connection, :migration, :migration_summary, :notice

  :flatten_params, :start_server, :set_print
}

