local concat, insert
do
  local _obj_0 = table
  concat, insert = _obj_0.concat, _obj_0.insert
end
local type, pairs, ipairs, tostring, getmetatable, setmetatable, table
do
  local _obj_0 = _G
  type, pairs, ipairs, tostring, getmetatable, setmetatable, table = _obj_0.type, _obj_0.pairs, _obj_0.ipairs, _obj_0.tostring, _obj_0.getmetatable, _obj_0.setmetatable, _obj_0.table
end
local unpack = unpack or table.unpack
local getfenv, setfenv
do
  local _obj_0 = require("lapis.util.fenv")
  getfenv, setfenv = _obj_0.getfenv, _obj_0.setfenv
end
local locked_fn, release_fn
do
  local _obj_0 = require("lapis.util.functions")
  locked_fn, release_fn = _obj_0.locked_fn, _obj_0.release_fn
end
local CONTENT_FOR_PREFIX = "_content_for_"
local escape_patt
do
  local punct = "[%^$()%.%[%]*+%-?]"
  escape_patt = function(str)
    return (str:gsub(punct, function(p)
      return "%" .. p
    end))
  end
end
local html_escape_entities = {
  ['&'] = '&amp;',
  ['<'] = '&lt;',
  ['>'] = '&gt;',
  ['"'] = '&quot;',
  ["'"] = '&#039;'
}
local html_unescape_entities = { }
for key, value in pairs(html_escape_entities) do
  html_unescape_entities[value] = key
end
local html_escape_pattern = "[" .. concat((function()
  local _accum_0 = { }
  local _len_0 = 1
  for char in pairs(html_escape_entities) do
    _accum_0[_len_0] = escape_patt(char)
    _len_0 = _len_0 + 1
  end
  return _accum_0
end)()) .. "]"
local escape
escape = function(text)
  if text:find("&", 1, true) or text:find("<", 1, true) or text:find(">", 1, true) or text:find('"', 1, true) or text:find("'", 1, true) then
    return (text:gsub(html_escape_pattern, html_escape_entities))
  else
    return text
  end
end
local unescape
unescape = function(text)
  return (text:gsub("(&[^&]-;)", function(enc)
    local decoded = html_unescape_entities[enc]
    if decoded then
      return decoded
    else
      return enc
    end
  end))
end
local void_tags = {
  "area",
  "base",
  "br",
  "col",
  "command",
  "embed",
  "hr",
  "img",
  "input",
  "keygen",
  "link",
  "meta",
  "param",
  "source",
  "track",
  "wbr"
}
for _index_0 = 1, #void_tags do
  local tag = void_tags[_index_0]
  void_tags[tag] = true
end
local classnames
classnames = function(t)
  if type(t) == "string" then
    return t
  end
  local ccs
  do
    local _accum_0 = { }
    local _len_0 = 1
    for k, v in pairs(t) do
      local _continue_0 = false
      repeat
        if type(k) == "number" then
          if v == "" then
            _continue_0 = true
            break
          end
          if type(v) == "table" then
            _accum_0[_len_0] = classnames(v)
          else
            _accum_0[_len_0] = tostring(v)
          end
        else
          if not (v) then
            _continue_0 = true
            break
          end
          _accum_0[_len_0] = k
        end
        _len_0 = _len_0 + 1
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    ccs = _accum_0
  end
  return table.concat(ccs, " ")
end
local check_attribute_name
do
  local invalid_name = "[%s%c\"'>/=]"
  local max_cached = 10000
  local valid_names = { }
  local cached_count = 0
  local _list_0 = {
    "accept",
    "action",
    "alt",
    "aria-hidden",
    "aria-label",
    "async",
    "autocomplete",
    "autofocus",
    "charset",
    "checked",
    "class",
    "cols",
    "colspan",
    "content",
    "crossorigin",
    "datetime",
    "defer",
    "dir",
    "disabled",
    "download",
    "enctype",
    "for",
    "height",
    "hidden",
    "href",
    "http-equiv",
    "id",
    "integrity",
    "label",
    "lang",
    "loading",
    "max",
    "maxlength",
    "media",
    "method",
    "min",
    "multiple",
    "name",
    "pattern",
    "placeholder",
    "property",
    "readonly",
    "rel",
    "required",
    "role",
    "rows",
    "rowspan",
    "selected",
    "sizes",
    "src",
    "srcset",
    "step",
    "style",
    "tabindex",
    "target",
    "title",
    "type",
    "value",
    "width",
    "cx",
    "cy",
    "d",
    "fill",
    "points",
    "r",
    "stroke",
    "stroke-linecap",
    "stroke-linejoin",
    "stroke-width",
    "version",
    "viewBox",
    "x",
    "x1",
    "x2",
    "xmlns",
    "y",
    "y1",
    "y2"
  }
  for _index_0 = 1, #_list_0 do
    local name = _list_0[_index_0]
    valid_names[name] = true
    cached_count = cached_count + 1
  end
  check_attribute_name = function(name)
    if valid_names[name] then
      return 
    end
    if name == "" or name:match(invalid_name) then
      error("html: invalid attribute name: " .. tostring(name))
    end
    if cached_count < max_cached then
      valid_names[name] = true
      cached_count = cached_count + 1
    end
  end
end
local element_attributes
element_attributes = function(buffer, t)
  if not (type(t) == "table") then
    return 
  end
  for k, v in pairs(t) do
    local _continue_0 = false
    repeat
      if type(k) == "string" and not k:match("^__") then
        check_attribute_name(k)
        local vtype = type(v)
        if vtype == "boolean" then
          if v then
            buffer:write(" ", k)
          end
        else
          if vtype == "table" and k == "class" then
            v = classnames(v)
            if v == "" then
              _continue_0 = true
              break
            end
          else
            v = tostring(v)
          end
          buffer:write(" ", k, "=", '"', escape(v), '"')
        end
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  return nil
end
local element
element = function(buffer, name, attrs, ...)
  do
    buffer:write("<", name)
    element_attributes(buffer, attrs)
    if void_tags[name] then
      local has_content = false
      local _list_0 = {
        attrs,
        ...
      }
      for _index_0 = 1, #_list_0 do
        local thing = _list_0[_index_0]
        local t = type(thing)
        local _exp_0 = t
        if "string" == _exp_0 then
          has_content = true
          break
        elseif "table" == _exp_0 then
          if thing[1] then
            has_content = true
            break
          end
        end
      end
      if not (has_content) then
        buffer:write("/>")
        return 
      end
    end
    buffer:write(">")
    buffer:write_escaped(attrs, ...)
    buffer:write("</", name, ">")
  end
end
local direct_envs = setmetatable({ }, {
  __mode = "k"
})
local supports_direct = _G.setfenv ~= nil
local _mark_direct
do
  local by_env = setmetatable({ }, {
    __mode = "kv"
  })
  _mark_direct = function(fn)
    if not (supports_direct) then
      return fn
    end
    local env = getfenv(fn)
    if direct_envs[env] then
      return fn
    end
    local direct_env = by_env[env]
    if not (direct_env) then
      direct_env = setmetatable({ }, {
        __index = env,
        __newindex = env,
        __metatable = false
      })
      by_env[env] = direct_env
      direct_envs[direct_env] = true
    end
    return setfenv(fn, direct_env)
  end
end
local RESERVED_NAMES
do
  local _tbl_0 = { }
  local _list_0 = {
    "_G",
    "_VERSION",
    "assert",
    "collectgarbage",
    "coroutine",
    "debug",
    "error",
    "getmetatable",
    "io",
    "ipairs",
    "math",
    "next",
    "os",
    "package",
    "pairs",
    "pcall",
    "print",
    "rawequal",
    "rawget",
    "rawset",
    "require",
    "select",
    "setmetatable",
    "string",
    "table",
    "tonumber",
    "tostring",
    "type",
    "unpack",
    "xpcall",
    "getfenv",
    "setfenv",
    "load",
    "loadstring",
    "loadfile",
    "dofile",
    "module",
    "newproxy",
    "gcinfo",
    "rawlen",
    "ngx",
    "jit",
    "bit"
  }
  for _index_0 = 1, #_list_0 do
    local name = _list_0[_index_0]
    _tbl_0[name] = true
  end
  RESERVED_NAMES = _tbl_0
end
local Buffer
do
  local _class_0
  local _base_0 = {
    builders = {
      html_5 = function(buffer, ...)
        buffer:write('<!DOCTYPE HTML>')
        if type((...)) == "table" then
          return buffer:element("html", ...)
        else
          return buffer:element("html", {
            lang = "en"
          }, ...)
        end
      end
    },
    with_temp = function(self, fn)
      local old_i, old_buffer = self.i, self.buffer
      self.i = 0
      self.buffer = { }
      fn()
      do
        local _with_0 = self.buffer
        self.i, self.buffer = old_i, old_buffer
        return _with_0
      end
    end,
    make_scope = function(self)
      self.scope = setmetatable({
        [Buffer] = true
      }, {
        __index = function(scope, name)
          local handler
          local _exp_0 = name
          if "widget" == _exp_0 then
            do
              local _base_1 = self
              local _fn_0 = _base_1.render_widget
              handler = function(...)
                return _fn_0(_base_1, ...)
              end
            end
          elseif "render" == _exp_0 then
            do
              local _base_1 = self
              local _fn_0 = _base_1.render
              handler = function(...)
                return _fn_0(_base_1, ...)
              end
            end
          elseif "capture" == _exp_0 then
            handler = function(fn)
              return table.concat(self:with_temp(fn))
            end
          elseif "element" == _exp_0 then
            handler = function(...)
              return element(self, ...)
            end
          elseif "text" == _exp_0 then
            do
              local _base_1 = self
              local _fn_0 = _base_1.write_escaped
              handler = function(...)
                return _fn_0(_base_1, ...)
              end
            end
          elseif "raw" == _exp_0 then
            do
              local _base_1 = self
              local _fn_0 = _base_1.write
              handler = function(...)
                return _fn_0(_base_1, ...)
              end
            end
          end
          if not (handler) then
            local default = self.old_env[name]
            if not (default == nil) then
              return default
            end
            if RESERVED_NAMES[name] then
              return nil
            end
          end
          if not (handler) then
            local builder = self.builders[name]
            if not (builder == nil) then
              return function(...)
                return builder(self, ...)
              end
            end
          end
          if not (handler) then
            handler = function(...)
              return element(self, name, ...)
            end
          end
          scope[name] = handler
          return handler
        end
      })
    end,
    render = function(self, mod_name, ...)
      local widget = require(mod_name)
      return self:render_widget(widget(...))
    end,
    render_widget = function(self, w)
      if w.__init and w.__base then
        w = w()
      end
      do
        local current = self.widget
        if current then
          w:_inherit_helpers(current)
        end
      end
      return w:render(self)
    end,
    call = function(self, fn, ...)
      local env = getfenv(fn)
      if env == self.scope then
        return fn()
      end
      if direct_envs[env] then
        return fn(...)
      end
      local before = self.old_env
      self.old_env = env or before
      local clone = locked_fn(fn)
      setfenv(clone, self.scope)
      local out = {
        clone(...)
      }
      release_fn(clone)
      self.old_env = before
      return unpack(out)
    end,
    attr = function(self, name, value)
      local _exp_0 = type(value)
      if "nil" == _exp_0 then
        local _scrap_0 = nil
      elseif "boolean" == _exp_0 then
        if value then
          self:write(" ", name)
        end
      else
        if type(value) == "table" and name == "class" then
          value = classnames(value)
          if value == "" then
            return 
          end
        else
          value = tostring(value)
        end
        self:write(" ", name, '="', escape(value), '"')
      end
    end,
    _hold = function(self, first, ...)
      local count = select("#", ...)
      if count == 0 then
        return first
      else
        return first, {
          n = count,
          ...
        }
      end
    end,
    _write_held = function(self, first, extra)
      if extra then
        return self:write(first, unpack(extra, 1, extra.n))
      else
        return self:write(first)
      end
    end,
    _write_escaped_held = function(self, first, extra)
      if extra then
        return self:write_escaped(first, unpack(extra, 1, extra.n))
      else
        return self:write_escaped(first)
      end
    end,
    element = function(self, name, ...)
      return element(self, name, ...)
    end,
    build = function(self, name, ...)
      local builder = self.builders[name]
      if builder == nil then
        return element(self, name, ...)
      else
        return builder(self, ...)
      end
    end,
    capture = function(self, fn)
      return concat(self:with_temp(fn))
    end,
    _element_held = function(self, name, first, extra)
      if extra then
        return element(self, name, first, unpack(extra, 1, extra.n))
      else
        return element(self, name, first)
      end
    end,
    write_escaped = function(self, thing, next_thing, ...)
      local _exp_0 = type(thing)
      if "string" == _exp_0 then
        self:write(escape(thing))
      elseif "table" == _exp_0 then
        for _index_0 = 1, #thing do
          local chunk = thing[_index_0]
          self:write_escaped(chunk)
        end
      else
        self:write(thing)
      end
      if next_thing then
        return self:write_escaped(next_thing, ...)
      end
    end,
    write = function(self, thing, next_thing, ...)
      local _exp_0 = type(thing)
      if "string" == _exp_0 then
        self.i = self.i + 1
        self.buffer[self.i] = thing
      elseif "number" == _exp_0 then
        self:write(tostring(thing))
      elseif "nil" == _exp_0 then
        local _scrap_0 = nil
      elseif "table" == _exp_0 then
        for _index_0 = 1, #thing do
          local chunk = thing[_index_0]
          self:write(chunk)
        end
      elseif "function" == _exp_0 then
        self:call(thing)
      else
        error("don't know how to handle: " .. type(thing))
      end
      if next_thing then
        return self:write(next_thing, ...)
      end
    end
  }
  _base_0.__index = _base_0
  _class_0 = setmetatable({
    __init = function(self, buffer)
      self.buffer = buffer
      self.old_env = _G
      self.i = #self.buffer
      return self:make_scope()
    end,
    __base = _base_0,
    __name = "Buffer"
  }, {
    __index = _base_0,
    __call = function(cls, ...)
      local _self_0 = setmetatable({}, _base_0)
      cls.__init(_self_0, ...)
      return _self_0
    end
  })
  _base_0.__class = _class_0
  Buffer = _class_0
end
local html_writer
html_writer = function(fn)
  return function(buffer)
    return Buffer(buffer):write(fn)
  end
end
local render_html
render_html = function(fn)
  local buffer = { }
  html_writer(fn)(buffer)
  return concat(buffer)
end
local HELPER_KEY = setmetatable({ }, {
  __tostring = function()
    return "::helper_key::"
  end
})
local is_mixins_class
is_mixins_class = function(cls)
  return rawget(cls, "_mixins_class") == true
end
local Widget
do
  local _class_0
  local _base_0 = {
    _set_helper_chain = function(self, chain)
      return rawset(self, HELPER_KEY, chain)
    end,
    _get_helper_chain = function(self)
      return rawget(self, HELPER_KEY)
    end,
    _find_helper = function(self, name)
      do
        local chain = self:_get_helper_chain()
        if chain then
          for _index_0 = 1, #chain do
            local h = chain[_index_0]
            local helper_val = h[name]
            if helper_val ~= nil then
              local value
              if type(helper_val) == "function" then
                value = function(w, ...)
                  return helper_val(h, ...)
                end
              else
                value = helper_val
              end
              return value
            end
          end
        end
      end
    end,
    _inherit_helpers = function(self, other)
      self._parent = other
      do
        local other_helpers = other:_get_helper_chain()
        if other_helpers then
          for _index_0 = 1, #other_helpers do
            local helper = other_helpers[_index_0]
            self:include_helper(helper)
          end
        end
      end
    end,
    include_helper = function(self, helper)
      do
        local helper_chain = self[HELPER_KEY]
        if helper_chain then
          insert(helper_chain, helper)
        else
          self:_set_helper_chain({
            helper
          })
        end
      end
      return nil
    end,
    content_for = function(self, name, val)
      local request = self.get_request and self:get_request()
      if not (request) then
        error("content_for called on a widget without a Request in the helper chain. content_for is only available in a request lifecycle")
      end
      if val == nil then
        self._buffer:write(request[CONTENT_FOR_PREFIX .. name])
        return 
      end
      local _exp_0 = type(val)
      if "string" == _exp_0 then
        val = escape(val)
      elseif "function" == _exp_0 then
        val = self._buffer:capture(val)
      else
        val = error("Got unknown type for content_for value: " .. tostring(type(val)))
      end
      request.__class.support.append_content_for(request, name, val)
    end,
    has_content_for = function(self, name)
      local request = self.get_request and self:get_request()
      if not (request) then
        return false
      end
      return not not request[CONTENT_FOR_PREFIX .. name]
    end,
    content = function(self) end,
    render_to_string = function(self, ...)
      local buffer = { }
      self:render(buffer, ...)
      return concat(buffer)
    end,
    render_to_file = function(self, file, ...)
      local opened_file = false
      if type(file) == "string" then
        opened_file = true
        file = assert(io.open(file, "w"))
      end
      local buffer = setmetatable({ }, {
        __newindex = function(self, key, val)
          file:write(val)
          return true
        end
      })
      self:render(buffer, ...)
      if opened_file then
        file:close()
      end
      return true
    end,
    render = function(self, buffer, ...)
      local old_buffer = rawget(self, "_buffer")
      if buffer.__class == Buffer then
        self._buffer = buffer
      else
        self._buffer = Buffer(buffer)
      end
      local old_widget = self._buffer.widget
      self._buffer.widget = self
      local meta = getmetatable(self)
      local index = meta.__index
      local index_is_fn = type(index) == "function"
      local seen_helpers = { }
      local scope = setmetatable({ }, {
        __tostring = meta.__tostring,
        __index = function(scope, key)
          local value
          if index_is_fn then
            value = index(scope, key)
          else
            value = index[key]
          end
          if type(value) == "function" then
            local wrapped
            if Widget.__base[key] and key ~= "content" then
              wrapped = value
            elseif supports_direct and direct_envs[getfenv(value)] then
              wrapped = value
            else
              wrapped = function(...)
                return self._buffer:call(value, ...)
              end
            end
            scope[key] = wrapped
            return wrapped
          end
          if value == nil and not seen_helpers[key] then
            local helper_value = self:_find_helper(key)
            seen_helpers[key] = true
            if helper_value ~= nil then
              scope[key] = helper_value
              return helper_value
            end
          end
          return value
        end
      })
      setmetatable(self, {
        __index = scope
      })
      self:content(...)
      setmetatable(self, meta)
      self._buffer.widget = old_widget
      self._buffer = old_buffer
    end
  }
  _base_0.__index = _base_0
  _class_0 = setmetatable({
    __init = function(self, opts)
      if opts then
        for k, v in pairs(opts) do
          if type(k) == "string" then
            self[k] = v
          end
        end
      end
    end,
    __base = _base_0,
    __name = "Widget"
  }, {
    __index = _base_0,
    __call = function(cls, ...)
      local _self_0 = setmetatable({}, _base_0)
      cls.__init(_self_0, ...)
      return _self_0
    end
  })
  _base_0.__class = _class_0
  local self = _class_0
  self.__inherited = function(self, cls)
    cls.__base.__call = function(self, ...)
      return self:render(...)
    end
  end
  self.get_mixins_class = function(model)
    local parent = model.__parent
    if not (parent) then
      error("model does not have parent class")
    end
    if is_mixins_class(parent) then
      return parent, false
    end
    local mixins_class
    do
      local _class_1
      local _parent_0 = model.__parent
      local _base_1 = { }
      _base_1.__index = _base_1
      setmetatable(_base_1, _parent_0.__base)
      _class_1 = setmetatable({
        __init = function(self, ...)
          return _class_1.__parent.__init(self, ...)
        end,
        __base = _base_1,
        __name = "mixins_class",
        __parent = _parent_0
      }, {
        __index = function(cls, name)
          local val = rawget(_base_1, name)
          if val == nil then
            local parent = rawget(cls, "__parent")
            if parent then
              return parent[name]
            end
          else
            return val
          end
        end,
        __call = function(cls, ...)
          local _self_0 = setmetatable({}, _base_1)
          cls.__init(_self_0, ...)
          return _self_0
        end
      })
      _base_1.__class = _class_1
      local self = _class_1
      self.__name = tostring(model.__name) .. "Mixins"
      self._mixins_class = true
      if _parent_0.__inherited then
        _parent_0.__inherited(_parent_0, _class_1)
      end
      mixins_class = _class_1
    end
    model.__parent = mixins_class
    setmetatable(model.__base, mixins_class.__base)
    return mixins_class, true
  end
  self.extend = function(self, name, tbl)
    local lua = require("lapis.lua")
    local _exp_0 = type(name)
    if "table" == _exp_0 or "function" == _exp_0 then
      tbl = name
      name = nil
    end
    if type(tbl) == "function" then
      tbl = {
        content = tbl
      }
    end
    local cls = lua.class(name or "ExtendedWidget", tbl, self)
    return cls, cls.__base
  end
  self.include = function(self, other_cls)
    local other_cls_name
    if type(other_cls) == "string" then
      other_cls, other_cls_name = require(other_cls), other_cls
    end
    if self == Widget then
      error("You attempted to call call Widget:include on the read-only Widget base class. You must create a sub-class to use include")
    end
    if other_cls == Widget then
      error("Your widget tried to include a class that extends from Widget. An included class should be a plain class and not another widget")
    end
    local mixins_class = self:get_mixins_class()
    if other_cls.__parent then
      self:include(other_cls.__parent)
    end
    if not (other_cls.__base) then
      error("Expecting a class when trying to include " .. tostring(other_cls_name or other_cls) .. " into " .. tostring(self.__name))
    end
    for k, v in pairs(other_cls.__base) do
      local _continue_0 = false
      repeat
        if k:match("^__") then
          _continue_0 = true
          break
        end
        mixins_class.__base[k] = v
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    return true
  end
  Widget = _class_0
end
return {
  Widget = Widget,
  Buffer = Buffer,
  html_writer = html_writer,
  render_html = render_html,
  escape = escape,
  unescape = unescape,
  classnames = classnames,
  element = element,
  is_mixins_class = is_mixins_class,
  _mark_direct = _mark_direct,
  RESERVED_NAMES = RESERVED_NAMES,
  CONTENT_FOR_PREFIX = CONTENT_FOR_PREFIX
}
