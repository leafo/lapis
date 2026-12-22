local escape, RESERVED_NAMES
do
  local _obj_0 = require("lapis.html")
  escape, RESERVED_NAMES = _obj_0.escape, _obj_0.RESERVED_NAMES
end
local compile = require("moonscript.compile")
local loadstring = loadstring or load
local unpack = unpack or table.unpack
local VOID_TAGS
do
  local _tbl_0 = { }
  local _list_0 = {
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
  for _index_0 = 1, #_list_0 do
    local name = _list_0[_index_0]
    _tbl_0[name] = true
  end
  VOID_TAGS = _tbl_0
end
local OTHER_GLOBALS
do
  local _tbl_0 = { }
  local _list_0 = {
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
    "super"
  }
  for _index_0 = 1, #_list_0 do
    local name = _list_0[_index_0]
    _tbl_0[name] = true
  end
  OTHER_GLOBALS = _tbl_0
end
local BUILDERS = {
  html_5 = true
}
local INVALID_ATTRIBUTE_NAME = "[%s%c\"'>/=]"
local MAX_TEMPS = 100
local MAX_FUNCTION_LOCALS = 150
local MIN_INLINE_BUDGET = 40
local MAX_FUNCTION_NODES = 7500
local MAX_FUNCTION_GUARDS = 300
local KEYWORD_VALUES = {
  ["true"] = true,
  ["false"] = true,
  ["nil"] = true
}
local KNOWN_GLOBALS
do
  local _tbl_0 = { }
  for name in pairs(RESERVED_NAMES) do
    if not OTHER_GLOBALS[name] then
      _tbl_0[name] = true
    end
  end
  KNOWN_GLOBALS = _tbl_0
end
local copy_tree
copy_tree = function(node, origin)
  if not (type(node) == "table") then
    return node
  end
  local out = setmetatable((function()
    local _tbl_0 = { }
    for k, v in pairs(node) do
      _tbl_0[k] = copy_tree(v, origin)
    end
    return _tbl_0
  end)(), getmetatable(node))
  if origin and (node[1] == "ref" or node[1] == "fndef") then
    origin[out] = node
  end
  return out
end
local inlinable
local function_size
do
  local count
  count = function(node, with_blocks)
    if not (type(node) == "table") then
      return 0
    end
    if node[1] == "fndef" and (node[4] == "slim" or node[4] == "fat") then
      if not (with_blocks and inlinable(node)) then
        return 1
      end
    end
    local size = node[1] == "class" and 40 or 1
    for k, v in pairs(node) do
      if type(k) == "number" and k > 0 then
        size = size + (function()
          if type(v) == "string" and k > 1 then
            return 1
          else
            return count(v, with_blocks)
          end
        end)()
      end
    end
    return size
  end
  function_size = function(fn, with_blocks)
    return count(fn[5], with_blocks)
  end
end
local estimate_locals
do
  local count_refs
  count_refs = function(node)
    if not (type(node) == "table") then
      return 0
    end
    if node[1] == "ref" then
      return 1
    end
    local count = 0
    for k, v in pairs(node) do
      if type(k) == "number" and k > 0 then
        count = count + count_refs(v)
      end
    end
    return count
  end
  local count_tables
  count_tables = function(node)
    if not (type(node) == "table") then
      return 0
    end
    local count = node[1] == "table" and 1 or 0
    for k, v in pairs(node) do
      if type(k) == "number" and k > 0 then
        count = count + count_tables(v)
      end
    end
    return count
  end
  local STATEMENTS
  do
    local _tbl_0 = { }
    local _list_0 = {
      "assign",
      "update",
      "import",
      "local",
      "export",
      "declare",
      "declare_with_shadows",
      "return",
      "break",
      "continue",
      "class",
      "comment"
    }
    for _index_0 = 1, #_list_0 do
      local name = _list_0[_index_0]
      _tbl_0[name] = true
    end
    STATEMENTS = _tbl_0
  end
  local walk
  walk = function(node)
    if not (type(node) == "table") then
      return 0
    end
    local a, b, c = node[2], node[3], node[4]
    local count = 0
    local _exp_0 = node[1]
    if "fndef" == _exp_0 then
      if type(a) == "table" and (c == "slim" or c == "fat") then
        return 0
      end
    elseif "assign" == _exp_0 then
      if type(a) == "table" and type(b) == "table" then
        count = count + (count_refs(a) + count_tables(a))
      end
    elseif "import" == _exp_0 or "local" == _exp_0 or "declare_with_shadows" == _exp_0 or "declare" == _exp_0 then
      if type(a) == "table" then
        count = count + (#a + 1)
      end
    elseif "for" == _exp_0 then
      if type(a) == "string" and type(b) == "table" then
        count = count + 5
      end
    elseif "foreach" == _exp_0 then
      if type(a) == "table" and type(b) == "table" then
        count = count + (count_refs(a) + count_tables(a) + #a + 8)
      end
    elseif "with" == _exp_0 or "switch" == _exp_0 or "comprehension" == _exp_0 or "tblcomprehension" == _exp_0 or "class" == _exp_0 or "if" == _exp_0 or "unless" == _exp_0 then
      count = count + 3
    end
    for k, v in pairs(node) do
      if type(k) == "number" and k > 0 then
        count = count + walk(v)
      end
    end
    return count
  end
  local peak
  local statement
  statement = function(stm, is_tag_call)
    if not (type(stm) == "table") then
      return 0, 0
    end
    local _exp_0 = stm[1]
    if "if" == _exp_0 or "unless" == _exp_0 then
      local own = walk(stm[2])
      local inner = peak(stm[3], is_tag_call)
      for i = 4, #stm do
        local _continue_0 = false
        repeat
          local clause = stm[i]
          if not (type(clause) == "table") then
            _continue_0 = true
            break
          end
          local _exp_1 = clause[1]
          if "elseif" == _exp_1 then
            own = own + walk(clause[2])
            inner = math.max(inner, peak(clause[3], is_tag_call))
          elseif "else" == _exp_1 then
            inner = math.max(inner, peak(clause[2], is_tag_call))
          else
            own = own + walk(clause)
          end
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
      return own, inner
    elseif "for" == _exp_0 then
      return 0, 5 + walk(stm[3]) + peak(stm[4], is_tag_call)
    elseif "foreach" == _exp_0 then
      local names = stm[2]
      local count = type(names) == "table" and count_refs(names) + count_tables(names) + #names or 0
      return 3, count + 5 + walk(stm[3]) + peak(stm[4], is_tag_call)
    elseif "while" == _exp_0 then
      return walk(stm[2]), peak(stm[3], is_tag_call)
    elseif "with" == _exp_0 then
      return 0, 3 + walk(stm[2]) + peak(stm[3], is_tag_call)
    elseif "do" == _exp_0 then
      return 0, peak(stm[2], is_tag_call)
    elseif "switch" == _exp_0 then
      local own = 3 + walk(stm[2])
      local inner = 0
      if type(stm[3]) == "table" then
        local _list_0 = stm[3]
        for _index_0 = 1, #_list_0 do
          local _continue_0 = false
          repeat
            local clause = _list_0[_index_0]
            if not (type(clause) == "table") then
              _continue_0 = true
              break
            end
            local _exp_1 = clause[1]
            if "case" == _exp_1 then
              own = own + walk(clause[2])
              inner = math.max(inner, peak(clause[3], is_tag_call))
            elseif "else" == _exp_1 then
              inner = math.max(inner, peak(clause[2], is_tag_call))
            else
              own = own + walk(clause)
            end
            _continue_0 = true
          until true
          if not _continue_0 then
            break
          end
        end
      end
      return own, inner
    elseif "decorated" == _exp_0 then
      local own, inner = statement(stm[2], is_tag_call)
      return own + 3 + walk(stm[3]), inner
    elseif "chain" == _exp_0 then
      if is_tag_call and is_tag_call(stm) then
        local own, inner = 0, 0
        local _list_0 = stm[3][2]
        for _index_0 = 1, #_list_0 do
          local arg = _list_0[_index_0]
          if inlinable(arg) then
            inner = math.max(inner, peak(arg[5], is_tag_call))
          else
            own = own + walk(arg)
          end
        end
        return own, inner
      elseif type(stm[#stm]) == "table" and stm[#stm][1] == "call" then
        return walk(stm), 0
      else
        return 1 + walk(stm), 0
      end
    else
      if STATEMENTS[stm[1]] then
        return walk(stm), 0
      else
        return 1 + walk(stm), 0
      end
    end
  end
  peak = function(stms, is_tag_call)
    if not (type(stms) == "table" and type(stms[1]) ~= "string") then
      return walk(stms)
    end
    local declared, most = 0, 0
    for _index_0 = 1, #stms do
      local stm = stms[_index_0]
      local own, inner = statement(stm, is_tag_call)
      most = math.max(most, declared + own + inner)
      declared = declared + own
    end
    return most
  end
  estimate_locals = function(fn, is_tag_call)
    return #fn[2] + 1 + peak(fn[5], is_tag_call)
  end
end
local is_node
is_node = function(node, kind)
  return type(node) == "table" and node[1] == kind
end
local scan_names
scan_names = function(tree, callback)
  local origin = { }
  local probe = copy_tree(tree, origin)
  local exports = false
  local functions = { }
  local undeclared = { }
  local NameBlock
  do
    local _class_0
    local _parent_0 = compile.RootBlock
    local _base_0 = {
      block = function(self, ...)
        do
          local child = _class_0.__parent.__base.block(self, ...)
          child.block = self.block
          child.value_compilers = self.value_compilers
          child.statement_compilers = self.statement_compilers
          return child
        end
      end
    }
    _base_0.__index = _base_0
    setmetatable(_base_0, _parent_0.__base)
    _class_0 = setmetatable({
      __init = function(self, ...)
        _class_0.__parent.__init(self, ...)
        local compilers = self.value_compilers
        self.value_compilers = setmetatable({
          ref = function(block, node)
            do
              local ref = origin[node]
              if ref then
                local name = node[2]
                local scope = block
                local found = false
                while scope do
                  local hidden = undeclared[scope]
                  if scope._names[name] ~= nil and not (hidden and hidden[name]) then
                    found = true
                    break
                  end
                  scope = scope.parent
                end
                callback(ref, found, functions)
              end
            end
            return compilers.ref(block, node)
          end,
          fndef = function(block, node, ...)
            table.insert(functions, origin[node] or false)
            local out = compilers.fndef(block, node, ...)
            table.remove(functions)
            return out
          end
        }, {
          __index = compilers
        })
        local statements = self.statement_compilers
        self.statement_compilers = setmetatable({
          export = function(...)
            exports = true
            return statements.export(...)
          end,
          assign = function(block, node, ...)
            local names, values = node[2], node[3]
            local fresh = { }
            for _index_0 = 1, #names do
              local name = names[_index_0]
              local real_name
              if type(name) == "string" then
                real_name = name
              elseif is_node(name, "ref") then
                real_name = name[2]
              end
              if real_name then
                if block:has_name(real_name, true) then
                  fresh = nil
                  break
                end
                fresh[real_name] = true
              elseif not is_node(name, "temp_name") then
                fresh = nil
                break
              end
            end
            if fresh then
              for _index_0 = 1, #values do
                local value = values[_index_0]
                if is_node(value, "fndef") then
                  fresh = nil
                  break
                end
              end
            end
            local before = undeclared[block]
            if fresh then
              undeclared[block] = fresh
            end
            local out = statements.assign(block, node, ...)
            undeclared[block] = before
            return out
          end
        }, {
          __index = statements
        })
      end,
      __base = _base_0,
      __name = "NameBlock",
      __parent = _parent_0
    }, {
      __index = function(cls, name)
        local val = rawget(_base_0, name)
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
        local _self_0 = setmetatable({}, _base_0)
        cls.__init(_self_0, ...)
        return _self_0
      end
    })
    _base_0.__class = _class_0
    if _parent_0.__inherited then
      _parent_0.__inherited(_parent_0, _class_0)
    end
    NameBlock = _class_0
  end
  local ok, code = pcall(compile.tree, probe, {
    scope = NameBlock
  })
  return ok and code and not exports
end
local resolve_names
resolve_names = function(tree)
  local names = { }
  local ok = scan_names(tree, function(ref, is_local)
    if is_local then
      names[ref] = "local"
    elseif names[ref] == nil then
      names[ref] = "global"
    end
  end)
  return ok and names
end
local global_reads
global_reads = function(tree)
  local reads = { }
  local ok = scan_names(tree, function(ref, is_local, functions)
    if is_local or ref[2] == "super" or KEYWORD_VALUES[ref[2]] then
      return 
    end
    for _index_0 = 1, #functions do
      local fn = functions[_index_0]
      if fn then
        local _update_0 = fn
        reads[_update_0] = reads[_update_0] or { }
        reads[fn][ref[2]] = true
      end
    end
  end)
  return ok and reads
end
local collect_used_names
do
  local walk
  walk = function(node, names)
    if not (type(node) == "table") then
      return 
    end
    if node[1] == "ref" and type(node[2]) == "string" then
      names[node[2]] = true
    end
    for k, v in pairs(node) do
      if type(k) == "number" and k > 0 then
        if type(v) == "string" then
          names[v] = true
        else
          walk(v, names)
        end
      end
    end
  end
  collect_used_names = function(tree)
    local names = { }
    walk(tree, names)
    return names
  end
end
local string_literal_value
string_literal_value = function(node)
  if not (is_node(node, "string") and #node == 3 and type(node[3]) == "string") then
    return nil
  end
  local code = compile.tree({
    {
      "return",
      {
        "string",
        node[2],
        node[3]
      }
    }
  })
  if not (code) then
    return nil
  end
  local fn = loadstring(code)
  if not (fn) then
    return nil
  end
  local success, value = pcall(fn)
  if success and type(value) == "string" then
    return value
  end
end
local integer_literal_value
integer_literal_value = function(node)
  if not (is_node(node, "number") and type(node[2]) == "string") then
    return nil
  end
  local digits = node[2]
  if not (digits:match("^%d+$")) then
    return nil
  end
  if digits == "0" or (not digits:match("^0") and #digits <= 9) then
    return digits
  end
end
local literal_value
literal_value = function(node)
  return string_literal_value(node) or integer_literal_value(node)
end
local string_node
string_node = function(value, pos)
  local encoded = value:gsub("[%c\\\"]", function(char)
    local _exp_0 = char
    if "\\" == _exp_0 then
      return "\\\\"
    elseif '"' == _exp_0 then
      return '\\"'
    elseif "\n" == _exp_0 then
      return "\\n"
    elseif "\r" == _exp_0 then
      return "\\r"
    elseif "\t" == _exp_0 then
      return "\\t"
    else
      return string.format("\\%03d", char:byte())
    end
  end)
  return {
    "string",
    '"',
    encoded,
    [-1] = pos
  }
end
local BUFFER_METHODS = {
  text = "write_escaped",
  raw = "write",
  widget = "render_widget",
  render = "render",
  capture = "capture",
  element = "element"
}
local SCOPED_STATEMENTS
do
  local _tbl_0 = { }
  local _list_0 = {
    "chain",
    "if",
    "unless",
    "for",
    "while",
    "do"
  }
  for _index_0 = 1, #_list_0 do
    local name = _list_0[_index_0]
    _tbl_0[name] = true
  end
  SCOPED_STATEMENTS = _tbl_0
end
local declares
declares = function(stms)
  for _index_0 = 1, #stms do
    local stm = stms[_index_0]
    if is_node(stm, "decorated") and (is_node(stm[3], "if") or is_node(stm[3], "unless")) then
      stm = stm[2]
    end
    if not (type(stm) == "table" and SCOPED_STATEMENTS[stm[1]]) then
      return true
    end
    if stm[1] == "chain" and not is_node(stm[#stm], "call") then
      return true
    end
  end
  return false
end
local is_pure
is_pure = function(node)
  local _exp_0 = type(node) == "table" and node[1]
  if "ref" == _exp_0 or "number" == _exp_0 or "fndef" == _exp_0 then
    return true
  elseif "string" == _exp_0 then
    return #node == 3 and type(node[3]) == "string"
  else
    return false
  end
end
local is_truthy
is_truthy = function(node)
  return is_node(node, "string") or is_node(node, "fndef") or is_node(node, "number")
end
local is_constant
is_constant = function(node)
  return is_pure(node) and not is_node(node, "ref")
end
local is_multi
is_multi = function(node)
  local _exp_0 = type(node) == "table" and node[1]
  if "ref" == _exp_0 or "self" == _exp_0 or "number" == _exp_0 or "string" == _exp_0 or "fndef" == _exp_0 or "table" == _exp_0 or "exp" == _exp_0 or "parens" == _exp_0 or "not" == _exp_0 or "minus" == _exp_0 or "length" == _exp_0 or "comprehension" == _exp_0 or "tblcomprehension" == _exp_0 then
    return false
  elseif "chain" == _exp_0 then
    return is_node(node[#node], "call")
  else
    return true
  end
end
local is_block
is_block = function(node)
  return is_node(node, "fndef") and node[4] == "slim" and #node[2] == 0
end
do
  local leaves_scope
  leaves_scope = function(node, in_loop)
    if not (type(node) == "table") then
      return false
    end
    local _exp_0 = node[1]
    if "return" == _exp_0 or "export" == _exp_0 then
      return true
    elseif "break" == _exp_0 or "continue" == _exp_0 then
      if not (in_loop) then
        return true
      end
    elseif "for" == _exp_0 or "foreach" == _exp_0 or "while" == _exp_0 then
      in_loop = true
    elseif "fndef" == _exp_0 then
      return false
    end
    local is_string = node[1] == "string"
    for k, v in pairs(node) do
      local _continue_0 = false
      repeat
        if not (type(k) == "number" and k > 0) then
          _continue_0 = true
          break
        end
        if type(v) == "table" then
          if leaves_scope(v, in_loop) then
            return true
          end
        elseif v == "..." and not is_string then
          return true
        end
        _continue_0 = true
      until true
      if not _continue_0 then
        break
      end
    end
    return false
  end
  inlinable = function(node)
    if not (is_block(node)) then
      return false
    end
    if not (type(node[3]) == "table" and #node[3] == 0) then
      return false
    end
    if not (type(node[5]) == "table") then
      return false
    end
    local _list_0 = node[5]
    for _index_0 = 1, #_list_0 do
      local stm = _list_0[_index_0]
      if leaves_scope(stm) then
        return false
      end
    end
    return true
  end
end
local Lowering
do
  local _class_0
  local _base_0 = {
    function_body = function(self, fn, buffer_name)
      if buffer_name == nil then
        buffer_name = self.buffer_name
      end
      local outer_budget, outer_inline, outer_buffer = self.temp_budget, self.inline, self.buffer_name
      local outer_guards = self.guard_budget
      self.buffer_name = buffer_name
      self.guard_budget = self.allow_guards and MAX_FUNCTION_GUARDS or 0
      local budget = MAX_FUNCTION_LOCALS - 1 - estimate_locals(fn, function(stm)
        return self:tag_name(stm) ~= nil
      end)
      self.inline = self.allow_inline and budget >= MIN_INLINE_BUDGET and function_size(fn, true) <= MAX_FUNCTION_NODES
      if not (self.inline) then
        budget = MAX_FUNCTION_LOCALS - 1 - estimate_locals(fn)
      end
      self.temp_budget = math.min(MAX_TEMPS, budget)
      if function_size(fn) > MAX_FUNCTION_NODES then
        self.temp_budget = 0
      end
      fn[5] = self:statements(fn[5])
      self.temp_budget, self.inline, self.buffer_name = outer_budget, outer_inline, outer_buffer
      self.guard_budget = outer_guards
    end,
    temp_name = function(self)
      while true do
        self.temp_count = self.temp_count + 1
        local name = "_wo_" .. tostring(self.temp_count)
        if not (self.used_names[name]) then
          return name
        end
      end
    end,
    global_name = function(self, ref)
      return self.names[ref] == "global" and not self.skip[ref[2]]
    end,
    element_name = function(self, name)
      return not BUFFER_METHODS[name] and name:match("^%a[%w_]*$") ~= nil
    end,
    tag_name = function(self, node)
      if not (is_node(node, "chain") and #node == 3) then
        return nil
      end
      local ref, call = node[2], node[3]
      if not (is_node(ref, "ref") and is_node(call, "call")) then
        return nil
      end
      local name = ref[2]
      if not (self:global_name(ref)) then
        return nil
      end
      if name == "element" then
        local args = call[2]
        local tag = type(args) == "table" and string_literal_value(args[1])
        if not (tag and tag:match("^%a[%w:_-]*$") and tag ~= "text" and tag ~= "raw") then
          return nil
        end
        return tag, (function()
          local _accum_0 = { }
          local _len_0 = 1
          for i = 2, #args do
            _accum_0[_len_0] = args[i]
            _len_0 = _len_0 + 1
          end
          return _accum_0
        end)(), true
      end
      if name == "text" or name == "raw" or self:element_name(name) then
        return name, call[2]
      end
    end,
    hoist = function(self, ops, slots, pos)
      local last_call = 0
      local first_attr = nil
      for i, slot in ipairs(slots) do
        local node = slot[1][slot[2]]
        local is_global = is_node(node, "ref") and self.names[node] ~= "local" and not KEYWORD_VALUES[node[2]]
        if is_global or not is_pure(node) then
          last_call = i
        end
        if slot[1][1] == "attr" then
          first_attr = first_attr or i
        end
      end
      for i, _des_0 in ipairs(slots) do
        local _continue_0 = false
        repeat
          local container, key, force
          container, key, force = _des_0[1], _des_0[2], _des_0[3]
          local node = container[key]
          local after_attr = first_attr and i > first_attr
          if not (force or i <= last_call or after_attr) then
            _continue_0 = true
            break
          end
          local name = self:temp_name()
          if force == "hold" then
            local extra = self:temp_name()
            table.insert(ops, {
              "hold",
              name,
              extra,
              node
            })
            container.extra = {
              "ref",
              extra,
              [-1] = pos
            }
          else
            table.insert(ops, {
              "eval",
              name,
              node
            })
          end
          container[key] = {
            "ref",
            name,
            [-1] = pos
          }
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end,
    attributes = function(self, tbl)
      local seen = { }
      local out = { }
      local _list_0 = tbl[2]
      for _index_0 = 1, #_list_0 do
        local item = _list_0[_index_0]
        if not (type(item) == "table" and #item == 2) then
          return nil
        end
        local key_node, value_node = item[1], item[2]
        local key
        if is_node(key_node, "key_literal") then
          key = key_node[2]
        else
          key = string_literal_value(key_node)
        end
        if not (type(key) == "string") then
          return nil
        end
        if key == "" or key:match(INVALID_ATTRIBUTE_NAME) or key:match("^__") then
          return nil
        end
        if seen[key] then
          return nil
        end
        seen[key] = true
        do
          local value = literal_value(value_node)
          if value then
            table.insert(out, {
              "static",
              " " .. tostring(key) .. "=\"" .. tostring(escape(value)) .. "\""
            })
          else
            table.insert(out, {
              "attr",
              key,
              value_node
            })
          end
        end
      end
      return out
    end,
    lower_call = function(self, node)
      local name, args = self:tag_name(node)
      if not (name) then
        return nil
      end
      local pos = node[-1]
      local is_element = name ~= "text" and name ~= "raw"
      local ops = { }
      local writes = { }
      local slots = { }
      local has_attributes = false
      local dynamic_first = false
      if is_element then
        table.insert(writes, {
          "static",
          "<" .. tostring(name)
        })
        local first = args[1]
        if is_node(first, "table") then
          local attrs = self:attributes(first)
          if not (attrs) then
            return nil
          end
          for _index_0 = 1, #attrs do
            local op = attrs[_index_0]
            if op[1] == "attr" then
              table.insert(slots, {
                op,
                3
              })
            end
            table.insert(writes, op)
          end
          has_attributes = true
        elseif first ~= nil and not is_truthy(first) then
          if VOID_TAGS[name] or self.guard_budget <= 0 then
            return nil
          end
          for _index_0 = 1, #args do
            local arg = args[_index_0]
            if is_node(arg, "fndef") then
              return nil
            end
          end
          dynamic_first = true
        end
      end
      local contents
      do
        local _accum_0 = { }
        local _len_0 = 1
        for i = (has_attributes and 2 or 1), #args do
          _accum_0[_len_0] = args[i]
          _len_0 = _len_0 + 1
        end
        contents = _accum_0
      end
      for _index_0 = 1, #contents do
        local arg = contents[_index_0]
        if is_node(arg, "table") then
          return nil
        end
      end
      local void = is_element and VOID_TAGS[name]
      local values
      do
        local _accum_0 = { }
        local _len_0 = 1
        for _index_0 = 1, #contents do
          local arg = contents[_index_0]
          _accum_0[_len_0] = literal_value(arg) or false
          _len_0 = _len_0 + 1
        end
        values = _accum_0
      end
      local inline = self.inline and is_element and not void
      if inline then
        inline = false
        for i, arg in ipairs(contents) do
          if inlinable(arg) then
            inline = true
          elseif not values[i] then
            inline = false
            break
          end
        end
      end
      if void and #contents == 0 then
        table.insert(writes, {
          "static",
          "/>"
        })
      elseif void then
        for _index_0 = 1, #contents do
          local arg = contents[_index_0]
          if not (string_literal_value(arg)) then
            return nil
          end
        end
        table.insert(writes, {
          "static",
          ">"
        })
      elseif is_element then
        table.insert(writes, {
          "static",
          ">"
        })
      end
      for i, arg in ipairs(contents) do
        local _continue_0 = false
        repeat
          do
            do
              local value = values[i]
              if value then
                table.insert(writes, {
                  "static",
                  name == "raw" and value or escape(value)
                })
                _continue_0 = true
                break
              end
            end
            if inline then
              table.insert(writes, {
                "block",
                arg[5]
              })
              _continue_0 = true
              break
            end
            local rest
            do
              local _accum_0 = { }
              local _len_0 = 1
              for k = i, #contents do
                _accum_0[_len_0] = contents[k]
                _len_0 = _len_0 + 1
              end
              rest = _accum_0
            end
            local guard = (i > 1 or has_attributes) and not is_truthy(rest[1])
            local nodes = {
              unpack(rest)
            }
            for k, node in ipairs(rest) do
              local _continue_1 = false
              repeat
                if is_constant(node) then
                  _continue_1 = true
                  break
                end
                local force
                if k == #rest and is_multi(node) then
                  if #rest > 1 then
                    return nil
                  end
                  if not (next(writes)) then
                    _continue_1 = true
                    break
                  end
                  force = "hold"
                elseif k == 1 and (guard or dynamic_first) then
                  force = true
                end
                table.insert(slots, {
                  nodes,
                  k,
                  force
                })
                _continue_1 = true
              until true
              if not _continue_1 then
                break
              end
            end
            table.insert(writes, {
              name == "raw" and "raw" or "escaped",
              nodes,
              guard
            })
            break
          end
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
      if is_element and not (void and #contents == 0) then
        table.insert(writes, {
          "static",
          "</" .. tostring(name) .. ">"
        })
      end
      if not (next(writes)) then
        return nil
      end
      self:hoist(ops, slots, pos)
      if self:count_temps(ops) + 1 > self.temp_budget then
        return nil
      end
      local target = ops
      if dynamic_first then
        target = { }
        self.guard_budget = self.guard_budget - 1
      end
      local content
      for _index_0 = 1, #writes do
        local op = writes[_index_0]
        do
          local nodes = (op[1] == "escaped" or op[1] == "raw") and op[2]
          if nodes then
            op[4] = nodes.extra
            nodes.extra = nil
            content = content or op
          end
        end
        table.insert(target, op)
      end
      if dynamic_first then
        table.insert(ops, {
          "guard",
          name,
          content[2],
          target,
          content[4]
        })
        self.uses_type = true
      end
      self.lowered_count = self.lowered_count + 1
      return ops
    end,
    emit = function(self, ops, pos)
      local merge
      merge = function(ops)
        local merged = { }
        for _index_0 = 1, #ops do
          local op = ops[_index_0]
          local last = merged[#merged]
          if op[1] == "static" and last and last[1] == "static" then
            local _update_0 = 2
            last[_update_0] = last[_update_0] .. op[2]
          elseif op[1] == "guard" then
            table.insert(merged, {
              "guard",
              op[2],
              op[3],
              merge(op[4]),
              op[5],
              op[6]
            })
          else
            table.insert(merged, {
              unpack(op)
            })
          end
        end
        return merged
      end
      local merged = merge(ops)
      local buffer = {
        "ref",
        self.buffer_name,
        [-1] = pos
      }
      self.uses_buffer = true
      local call
      call = function(method, args)
        return {
          "chain",
          buffer,
          {
            "colon",
            method
          },
          {
            "call",
            args
          },
          [-1] = pos
        }
      end
      local out = { }
      local emit_ops
      emit_ops = function(merged, out)
        for _index_0 = 1, #merged do
          local _continue_0 = false
          repeat
            local op = merged[_index_0]
            if op[1] == "block" and not declares(op[2]) then
              local _list_0 = op[2]
              for _index_1 = 1, #_list_0 do
                local stm = _list_0[_index_1]
                table.insert(out, stm)
              end
              _continue_0 = true
              break
            end
            table.insert(out, (function()
              local _exp_0 = op[1]
              if "guard" == _exp_0 then
                local _, name, nodes, inner, extra
                _, name, nodes, inner, extra = op[1], op[2], op[3], op[4], op[5]
                local builder
                if extra then
                  builder = call("_element_held", {
                    string_node(name, pos),
                    copy_tree(nodes[1]),
                    copy_tree(extra)
                  })
                else
                  local args
                  do
                    local _accum_0 = { }
                    local _len_0 = 1
                    for _index_1 = 1, #nodes do
                      local node = nodes[_index_1]
                      _accum_0[_len_0] = copy_tree(node)
                      _len_0 = _len_0 + 1
                    end
                    args = _accum_0
                  end
                  table.insert(args, 1, string_node(name, pos))
                  builder = call("element", args)
                end
                local is_table = {
                  "exp",
                  {
                    "chain",
                    {
                      "ref",
                      self.type_name,
                      [-1] = pos
                    },
                    {
                      "call",
                      {
                        copy_tree(nodes[1])
                      }
                    },
                    [-1] = pos
                  },
                  "==",
                  string_node("table", pos),
                  [-1] = pos
                }
                return {
                  "if",
                  is_table,
                  {
                    builder
                  },
                  {
                    "else",
                    emit_ops(inner, { })
                  },
                  [-1] = pos
                }
              elseif "static" == _exp_0 then
                return call("write", {
                  string_node(op[2], pos)
                })
              elseif "eval" == _exp_0 then
                return {
                  "assign",
                  {
                    {
                      "ref",
                      op[2],
                      [-1] = pos
                    }
                  },
                  {
                    op[3]
                  },
                  [-1] = pos
                }
              elseif "hold" == _exp_0 then
                return {
                  "assign",
                  {
                    {
                      "ref",
                      op[2],
                      [-1] = pos
                    },
                    {
                      "ref",
                      op[3],
                      [-1] = pos
                    }
                  },
                  {
                    call("_hold", {
                      op[4]
                    })
                  },
                  [-1] = pos
                }
              elseif "attr" == _exp_0 then
                return call("attr", {
                  string_node(op[2], pos),
                  op[3]
                })
              elseif "block" == _exp_0 then
                return {
                  "do",
                  op[2],
                  [-1] = pos
                }
              elseif "escaped" == _exp_0 or "raw" == _exp_0 then
                local write
                if op[4] then
                  write = call(op[1] == "raw" and "_write_held" or "_write_escaped_held", {
                    op[2][1],
                    op[4]
                  })
                else
                  write = call(op[1] == "raw" and "write" or "write_escaped", op[2])
                end
                if op[3] then
                  return {
                    "if",
                    op[2][1],
                    {
                      write
                    },
                    [-1] = pos
                  }
                else
                  return write
                end
              end
            end)())
            _continue_0 = true
          until true
          if not _continue_0 then
            break
          end
        end
        return out
      end
      emit_ops(merged, out)
      if #out == 1 and not declares(out) then
        return out[1]
      else
        return {
          "do",
          out,
          [-1] = pos
        }
      end
    end,
    count_temps = function(self, ops)
      local count = 0
      for _index_0 = 1, #ops do
        local op = ops[_index_0]
        local _exp_0 = op[1]
        if "eval" == _exp_0 then
          count = count + 1
        elseif "hold" == _exp_0 then
          count = count + 2
        end
      end
      return count
    end,
    blocks = function(self, ops, used)
      if used == nil then
        used = 0
      end
      local temps = self:count_temps(ops)
      local out = { }
      for _index_0 = 1, #ops do
        local _continue_0 = false
        repeat
          local op = ops[_index_0]
          local _exp_0 = op[1]
          if "block" == _exp_0 then
            local outer_budget = self.temp_budget
            self.temp_budget = self.temp_budget - (used + temps)
            local body, before, after = self:statements(op[2], true)
            self.temp_budget = outer_budget
            self.inlined_count = self.inlined_count + 1
            if before then
              table.insert(out, {
                "static",
                before
              })
            end
            if next(body) then
              op[2] = body
              table.insert(out, op)
            end
            if after then
              table.insert(out, {
                "static",
                after
              })
            end
            _continue_0 = true
            break
          elseif "eval" == _exp_0 then
            if is_block(op[3]) then
              self:function_body(op[3])
            end
          elseif "escaped" == _exp_0 or "raw" == _exp_0 then
            local _list_0 = op[2]
            for _index_1 = 1, #_list_0 do
              local node = _list_0[_index_1]
              if is_block(node) then
                self:function_body(node)
              end
            end
          end
          table.insert(out, op)
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
      for i = #ops, 1, -1 do
        ops[i] = nil
      end
      for i, op in ipairs(out) do
        ops[i] = op
      end
    end,
    statements = function(self, stms, edges)
      if not (type(stms) == "table") then
        return stms
      end
      local out = { }
      local pending, pending_pos, before, after, at_start
      local static_edge
      static_edge = function(from_end)
        local first, last = 1, #pending
        if from_end then
          first = last + 1
          while first > 1 and pending[first - 1][1] == "static" do
            first = first - 1
          end
        else
          last = 0
          while pending[last + 1] and pending[last + 1][1] == "static" do
            last = last + 1
          end
        end
        if first > last then
          return nil
        end
        local edge = table.concat((function()
          local _accum_0 = { }
          local _len_0 = 1
          for i = first, last do
            _accum_0[_len_0] = pending[i][2]
            _len_0 = _len_0 + 1
          end
          return _accum_0
        end)())
        do
          local _accum_0 = { }
          local _len_0 = 1
          for i, op in ipairs(pending) do
            if i < first or i > last then
              _accum_0[_len_0] = op
              _len_0 = _len_0 + 1
            end
          end
          pending = _accum_0
        end
        return edge
      end
      local flush
      flush = function(last)
        if pending then
          if edges then
            if not (at_start == false or next(out)) then
              before = static_edge()
            end
            if last then
              after = static_edge(true)
            end
          end
          at_start = false
          if next(pending) then
            local node = self:emit(pending, pending_pos)
            if node[1] == "do" and not declares(node[2]) then
              local _list_0 = node[2]
              for _index_0 = 1, #_list_0 do
                local stm = _list_0[_index_0]
                table.insert(out, stm)
              end
            else
              table.insert(out, node)
            end
          end
          pending = nil
        end
      end
      for _index_0 = 1, #stms do
        local _continue_0 = false
        repeat
          local stm = stms[_index_0]
          local ops = self:lower_call(stm)
          if not (ops) then
            flush()
            table.insert(out, self:statement(stm))
            _continue_0 = true
            break
          end
          if pending and self:count_temps(pending) + self:count_temps(ops) + 1 > self.temp_budget then
            flush()
          end
          self:blocks(ops, pending and self:count_temps(pending) or 0)
          if pending then
            for _index_1 = 1, #ops do
              local op = ops[_index_1]
              table.insert(pending, op)
            end
          else
            pending = ops
            pending_pos = stm[-1]
          end
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
      flush(true)
      return out, before, after
    end,
    statement = function(self, stm)
      if not (type(stm) == "table") then
        return stm
      end
      local _exp_0 = stm[1]
      if "if" == _exp_0 or "unless" == _exp_0 then
        stm[3] = self:statements(stm[3])
        for i = 4, #stm do
          local clause = stm[i]
          if is_node(clause, "elseif") then
            clause[3] = self:statements(clause[3])
          elseif is_node(clause, "else") then
            clause[2] = self:statements(clause[2])
          end
        end
      elseif "for" == _exp_0 or "foreach" == _exp_0 then
        stm[4] = self:statements(stm[4])
      elseif "while" == _exp_0 or "with" == _exp_0 then
        stm[3] = self:statements(stm[3])
      elseif "do" == _exp_0 then
        stm[2] = self:statements(stm[2])
      elseif "switch" == _exp_0 then
        if type(stm[3]) == "table" then
          local _list_0 = stm[3]
          for _index_0 = 1, #_list_0 do
            local clause = _list_0[_index_0]
            if is_node(clause, "case") then
              clause[3] = self:statements(clause[3])
            elseif is_node(clause, "else") then
              clause[2] = self:statements(clause[2])
            end
          end
        end
      elseif "decorated" == _exp_0 then
        do
          local ops = self:lower_call(stm[2])
          if ops then
            self:blocks(ops)
            stm[2] = self:emit(ops, stm[2][-1])
          end
        end
      elseif "chain" == _exp_0 then
        if self:tag_name(stm) then
          local _list_0 = stm[3][2]
          for _index_0 = 1, #_list_0 do
            local arg = _list_0[_index_0]
            if is_block(arg) then
              self:function_body(arg)
            end
          end
        end
      end
      return stm
    end,
    builder_calls = function(self, fn, buffer)
      local scope_name
      scope_name = function(node)
        return is_node(node, "ref") and self.names[node] == "global" and not self.real_globals[node[2]]
      end
      local walk
      local visit
      visit = function(node, key)
        local child = node[key]
        if scope_name(child) then
          local pos = child[-1]
          node[key] = {
            "chain",
            {
              "ref",
              buffer,
              [-1] = pos
            },
            {
              "dot",
              "scope"
            },
            {
              "dot",
              child[2]
            },
            [-1] = pos
          }
          self.rewritten_count = self.rewritten_count + 1
          self.uses_buffer = true
        else
          return walk(child)
        end
      end
      local targets
      targets = function(names)
        for _index_0 = 1, #names do
          local name = names[_index_0]
          if is_node(name, "chain") then
            walk(name)
          end
        end
      end
      walk = function(node)
        if not (type(node) == "table") then
          return 
        end
        local _exp_0 = node[1]
        if "class" == _exp_0 then
          return 
        elseif "declare" == _exp_0 or "declare_with_shadows" == _exp_0 or "local" == _exp_0 or "export" == _exp_0 then
          return 
        elseif "fndef" == _exp_0 then
          if node[4] == "fat" then
            return 
          end
          if type(node[2]) == "table" then
            local _list_0 = node[2]
            for _index_0 = 1, #_list_0 do
              local arg = _list_0[_index_0]
              if type(arg) == "table" then
                visit(arg, 2)
              end
            end
          end
          walk(node[5])
          return 
        elseif "assign" == _exp_0 then
          if type(node[2]) == "table" then
            targets(node[2])
            walk(node[3])
            return 
          end
        elseif "update" == _exp_0 then
          targets({
            node[2]
          })
          visit(node, 4)
          return 
        elseif "foreach" == _exp_0 then
          walk(node[3])
          walk(node[4])
          return 
        elseif "import" == _exp_0 then
          visit(node, 3)
          return 
        elseif "chain" == _exp_0 then
          local ref, call = node[2], node[3]
          if scope_name(ref) then
            local name = ref[2]
            local pos = node[-1]
            local method
            if is_node(call, "call") and type(call[2]) == "table" then
              if self.builders[name] then
                method = "build"
              elseif not self.skip[name] then
                method = BUFFER_METHODS[name] or self:element_name(name) and "element"
              end
            end
            node[2] = {
              "ref",
              buffer,
              [-1] = pos
            }
            if method then
              if not (BUFFER_METHODS[name]) then
                table.insert(call[2], 1, string_node(name, pos))
              end
              table.insert(node, 3, {
                "colon",
                method
              })
            else
              table.insert(node, 3, {
                "dot",
                "scope"
              })
              table.insert(node, 4, {
                "dot",
                name
              })
            end
            self.rewritten_count = self.rewritten_count + 1
            self.uses_buffer = true
          end
        end
        for k, v in pairs(node) do
          if type(k) == "number" and k > 0 then
            visit(node, k)
          end
        end
      end
      return walk(fn[5])
    end,
    class_body = function(self, body)
      if not (type(body) == "table") then
        return 
      end
      for _index_0 = 1, #body do
        local _continue_0 = false
        repeat
          local item = body[_index_0]
          if not (is_node(item, "props")) then
            _continue_0 = true
            break
          end
          for i = 2, #item do
            local _continue_1 = false
            repeat
              local pair = item[i]
              if not (type(pair) == "table") then
                _continue_1 = true
                break
              end
              local key, value = pair[1], pair[2]
              if not (is_node(key, "key_literal")) then
                _continue_1 = true
                break
              end
              if not (is_node(value, "fndef") and value[4] == "fat") then
                _continue_1 = true
                break
              end
              if not (type(value[5]) == "table") then
                _continue_1 = true
                break
              end
              local buffer = self:temp_name()
              self.uses_buffer = false
              self:function_body(value, buffer)
              self:builder_calls(value, buffer)
              if self.uses_buffer then
                local pos = value[-1]
                table.insert(value[5], 1, {
                  "assign",
                  {
                    {
                      "ref",
                      buffer,
                      [-1] = pos
                    }
                  },
                  {
                    {
                      "self",
                      "_buffer",
                      [-1] = pos
                    }
                  },
                  [-1] = pos
                })
              end
              _continue_1 = true
            until true
            if not _continue_1 then
              break
            end
          end
          _continue_0 = true
        until true
        if not _continue_0 then
          break
        end
      end
    end
  }
  _base_0.__index = _base_0
  _class_0 = setmetatable({
    __init = function(self, names, skip, builders, real_globals, used_names, allow_inline, allow_guards)
      if allow_inline == nil then
        allow_inline = true
      end
      if allow_guards == nil then
        allow_guards = true
      end
      self.names, self.skip, self.builders, self.real_globals, self.used_names, self.allow_inline, self.allow_guards = names, skip, builders, real_globals, used_names, allow_inline, allow_guards
      self.temp_count = 0
      self.lowered_count = 0
      self.temp_budget = 0
      self.inline = false
      self.inlined_count = 0
      self.rewritten_count = 0
      self.guard_budget = 0
      self.type_name = "_wo_type"
      while self.used_names[self.type_name] do
        self.type_name = self.type_name .. "_"
      end
    end,
    __base = _base_0,
    __name = "Lowering"
  }, {
    __index = _base_0,
    __call = function(cls, ...)
      local _self_0 = setmetatable({}, _base_0)
      cls.__init(_self_0, ...)
      return _self_0
    end
  })
  _base_0.__class = _class_0
  Lowering = _class_0
end
local direct_methods
direct_methods = function(tree, used_names, opts)
  local reads = global_reads(tree)
  if not (reads) then
    return 0
  end
  local known = KNOWN_GLOBALS
  if opts and opts.globals then
    known = setmetatable((function()
      local _tbl_0 = { }
      local _list_0 = opts.globals
      for _index_0 = 1, #_list_0 do
        local name = _list_0[_index_0]
        _tbl_0[name] = true
      end
      return _tbl_0
    end)(), {
      __index = KNOWN_GLOBALS
    })
  end
  local direct_name = "_wo_direct"
  while used_names[direct_name] do
    direct_name = direct_name .. "_"
  end
  local count = 0
  for _index_0 = 1, #tree do
    local _continue_0 = false
    repeat
      local stm = tree[_index_0]
      if not (is_node(stm, "class")) then
        _continue_0 = true
        break
      end
      if not (type(stm[4]) == "table") then
        _continue_0 = true
        break
      end
      local _list_0 = stm[4]
      for _index_1 = 1, #_list_0 do
        local _continue_1 = false
        repeat
          local item = _list_0[_index_1]
          if not (is_node(item, "props")) then
            _continue_1 = true
            break
          end
          for i = 2, #item do
            local _continue_2 = false
            repeat
              local pair = item[i]
              if not (type(pair) == "table") then
                _continue_2 = true
                break
              end
              local key, value = pair[1], pair[2]
              if not (is_node(key, "key_literal") and key[2] ~= "new") then
                _continue_2 = true
                break
              end
              if not (is_node(value, "fndef") and value[4] == "fat") then
                _continue_2 = true
                break
              end
              local globals = reads[value] or { }
              local qualifies = true
              for name in pairs(globals) do
                if not (known[name]) then
                  qualifies = false
                  break
                end
              end
              if not (qualifies) then
                _continue_2 = true
                break
              end
              local pos = value[-1]
              pair[2] = {
                "chain",
                {
                  "ref",
                  direct_name,
                  [-1] = pos
                },
                {
                  "call",
                  {
                    value
                  }
                },
                [-1] = pos
              }
              count = count + 1
              _continue_2 = true
            until true
            if not _continue_2 then
              break
            end
          end
          _continue_1 = true
        until true
        if not _continue_1 then
          break
        end
      end
      _continue_0 = true
    until true
    if not _continue_0 then
      break
    end
  end
  if count > 0 then
    table.insert(tree, 1, {
      "assign",
      {
        {
          "ref",
          direct_name
        }
      },
      {
        {
          "chain",
          {
            "ref",
            "require"
          },
          {
            "call",
            {
              string_node("lapis.html", 0)
            }
          },
          {
            "dot",
            "_mark_direct"
          },
          [-1] = 0
        }
      },
      [-1] = 0
    })
  end
  return count
end
local lower_tree
lower_tree = function(tree, names, opts, allow_inline, allow_guards)
  local real_globals
  do
    local _tbl_0 = { }
    for name in pairs(OTHER_GLOBALS) do
      _tbl_0[name] = true
    end
    real_globals = _tbl_0
  end
  for name in pairs(KNOWN_GLOBALS) do
    real_globals[name] = true
  end
  for name in pairs(KEYWORD_VALUES) do
    real_globals[name] = true
  end
  if opts and opts.globals then
    local _list_0 = opts.globals
    for _index_0 = 1, #_list_0 do
      local name = _list_0[_index_0]
      real_globals[name] = true
    end
  end
  local builders
  do
    local _tbl_0 = { }
    for name in pairs(BUILDERS) do
      if not real_globals[name] then
        _tbl_0[name] = true
      end
    end
    builders = _tbl_0
  end
  if opts and opts.skip then
    local _list_0 = opts.skip
    for _index_0 = 1, #_list_0 do
      local name = _list_0[_index_0]
      if not (real_globals[name] or BUFFER_METHODS[name]) then
        builders[name] = true
      end
    end
  end
  local skip
  do
    local _tbl_0 = { }
    for name in pairs(real_globals) do
      _tbl_0[name] = true
    end
    skip = _tbl_0
  end
  for name in pairs(builders) do
    skip[name] = true
  end
  if opts and opts.skip then
    local _list_0 = opts.skip
    for _index_0 = 1, #_list_0 do
      local name = _list_0[_index_0]
      skip[name] = true
    end
  end
  local used_names = collect_used_names(tree)
  local lowering = Lowering(names, skip, builders, real_globals, used_names, allow_inline, allow_guards)
  for _index_0 = 1, #tree do
    local stm = tree[_index_0]
    if is_node(stm, "class") then
      lowering:class_body(stm[4])
    end
  end
  if lowering.uses_type then
    table.insert(tree, 1, {
      "assign",
      {
        {
          "ref",
          lowering.type_name
        }
      },
      {
        {
          "ref",
          "type"
        }
      },
      [-1] = 0
    })
  end
  local direct_count = direct_methods(tree, used_names, opts)
  return tree, lowering.lowered_count, lowering.inlined_count, lowering.rewritten_count, direct_count
end
local loads
loads = function(tree)
  local ok, code = pcall(compile.tree, copy_tree(tree))
  if not (ok and code) then
    return false
  end
  return loadstring(code) ~= nil
end
local optimize
optimize = function(tree, opts)
  local names = resolve_names(tree)
  if not (names) then
    return tree, 0, 0, 0, 0
  end
  if opts and opts.verify == false then
    return lower_tree(tree, names, opts, true, true)
  end
  local _list_0 = {
    {
      true,
      true
    },
    {
      false,
      true
    },
    {
      false,
      false
    }
  }
  for _index_0 = 1, #_list_0 do
    local _des_0 = _list_0[_index_0]
    local allow_inline, allow_guards
    allow_inline, allow_guards = _des_0[1], _des_0[2]
    local origin = { }
    local copy = copy_tree(tree, origin)
    local out, lowered, inlined, rewritten, direct = lower_tree(copy, (function()
      local _tbl_0 = { }
      for ref, source in pairs(origin) do
        _tbl_0[ref] = names[source]
      end
      return _tbl_0
    end)(), opts, allow_inline, allow_guards)
    if lowered == 0 and rewritten == 0 and direct == 0 then
      return tree, 0, 0, 0, 0
    end
    if loads(out) then
      return out, lowered, inlined, rewritten, direct
    end
  end
  return tree, 0, 0, 0, 0
end
return setmetatable({
  configure = function(opts)
    return function(tree)
      return optimize(tree, opts)
    end
  end
}, {
  __call = function(self, tree)
    return optimize(tree)
  end
})
