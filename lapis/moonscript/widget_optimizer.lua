local escape
escape = require("lapis.html").escape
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
local ELEMENT_TAGS
do
  local _tbl_0 = { }
  local _list_0 = {
    "a",
    "abbr",
    "address",
    "area",
    "article",
    "aside",
    "audio",
    "b",
    "base",
    "blockquote",
    "body",
    "br",
    "button",
    "canvas",
    "caption",
    "cite",
    "code",
    "col",
    "colgroup",
    "datalist",
    "dd",
    "del",
    "details",
    "dfn",
    "dialog",
    "div",
    "dl",
    "dt",
    "em",
    "embed",
    "fieldset",
    "figcaption",
    "figure",
    "footer",
    "form",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "head",
    "header",
    "hr",
    "html",
    "i",
    "iframe",
    "img",
    "input",
    "ins",
    "kbd",
    "label",
    "legend",
    "li",
    "link",
    "main",
    "map",
    "mark",
    "meta",
    "meter",
    "nav",
    "noscript",
    "object",
    "ol",
    "optgroup",
    "option",
    "p",
    "param",
    "picture",
    "pre",
    "progress",
    "q",
    "s",
    "samp",
    "script",
    "section",
    "small",
    "source",
    "span",
    "strong",
    "style",
    "sub",
    "summary",
    "sup",
    "tbody",
    "td",
    "textarea",
    "tfoot",
    "th",
    "thead",
    "time",
    "title",
    "tr",
    "u",
    "ul",
    "var",
    "video",
    "wbr",
    "svg",
    "path",
    "circle",
    "g",
    "rect",
    "line",
    "polygon",
    "polyline"
  }
  for _index_0 = 1, #_list_0 do
    local name = _list_0[_index_0]
    _tbl_0[name] = true
  end
  ELEMENT_TAGS = _tbl_0
end
local INVALID_ATTRIBUTE_NAME = "[%s%c\"'>/=]"
local MAX_TEMPS = 100
local MAX_FUNCTION_LOCALS = 150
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
        count = count + count_refs(a)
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
        count = count + (count_refs(a) + #a + 5)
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
  estimate_locals = function(fn)
    local count = #fn[2] + 1
    local _list_0 = fn[5]
    for _index_0 = 1, #_list_0 do
      local stm = _list_0[_index_0]
      count = count + walk(stm)
    end
    return count
  end
end
local is_node
is_node = function(node, kind)
  return type(node) == "table" and node[1] == kind
end
local collect_bound_names
do
  local collect_refs
  collect_refs = function(node, names)
    if not (type(node) == "table") then
      return 
    end
    if node[1] == "ref" and type(node[2]) == "string" then
      names[node[2]] = true
      return 
    end
    for k, v in pairs(node) do
      if type(k) == "number" and k > 0 then
        collect_refs(v, names)
      end
    end
  end
  local collect_name_list
  collect_name_list = function(list, names)
    if not (type(list) == "table") then
      return 
    end
    for _index_0 = 1, #list do
      local item = list[_index_0]
      if type(item) == "string" then
        names[item] = true
      else
        collect_refs(item, names)
        if is_node(item, "colon") and type(item[2]) == "string" then
          names[item[2]] = true
        end
      end
    end
  end
  local walk
  walk = function(node, names)
    if not (type(node) == "table") then
      return 
    end
    local a, b, c = node[2], node[3], node[4]
    local _exp_0 = node[1]
    if "assign" == _exp_0 then
      if type(a) == "table" and type(b) == "table" then
        for _index_0 = 1, #a do
          local target = a[_index_0]
          collect_refs(target, names)
        end
      end
    elseif "update" == _exp_0 then
      if type(a) == "table" and type(b) == "string" then
        collect_refs(a, names)
      end
    elseif "import" == _exp_0 or "local" == _exp_0 or "export" == _exp_0 or "declare_with_shadows" == _exp_0 or "declare" == _exp_0 then
      collect_name_list(a, names)
    elseif "fndef" == _exp_0 then
      if type(a) == "table" and (c == "slim" or c == "fat") then
        for _index_0 = 1, #a do
          local _continue_0 = false
          repeat
            local arg = a[_index_0]
            if not (type(arg) == "table") then
              _continue_0 = true
              break
            end
            local name = arg[1]
            if is_node(name, "self") or is_node(name, "self_class") then
              name = name[2]
            end
            if type(name) == "string" then
              names[name] = true
            end
            _continue_0 = true
          until true
          if not _continue_0 then
            break
          end
        end
      end
    elseif "for" == _exp_0 then
      if type(a) == "string" and type(b) == "table" then
        names[a] = true
      end
    elseif "foreach" == _exp_0 then
      if type(a) == "table" and type(b) == "table" then
        collect_name_list(a, names)
      end
    elseif "class" == _exp_0 then
      if type(a) == "string" then
        names[a] = true
      else
        collect_refs(a, names)
      end
    end
    for k, v in pairs(node) do
      if type(k) == "number" and k > 0 then
        walk(v, names)
      end
    end
  end
  collect_bound_names = function(tree)
    local names = { }
    walk(tree, names)
    return names
  end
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
  local compile = require("moonscript.compile")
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
local Lowering
do
  local _class_0
  local _base_0 = {
    function_body = function(self, fn)
      local outer_budget = self.temp_budget
      self.temp_budget = math.min(MAX_TEMPS, MAX_FUNCTION_LOCALS - estimate_locals(fn))
      fn[5] = self:statements(fn[5])
      self.temp_budget = outer_budget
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
    tag_name = function(self, node)
      if not (is_node(node, "chain") and #node == 3) then
        return nil
      end
      local ref, call = node[2], node[3]
      if not (is_node(ref, "ref") and is_node(call, "call")) then
        return nil
      end
      local name = ref[2]
      if self.bound_names[name] then
        return nil
      end
      if name == "text" or name == "raw" or ELEMENT_TAGS[name] then
        return name
      end
    end,
    hoist = function(self, ops, slots, pos)
      local last_call = 0
      local first_attr = nil
      for i, slot in ipairs(slots) do
        if not (is_pure(slot[1][slot[2]])) then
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
      local name = self:tag_name(node)
      if not (name) then
        return nil
      end
      local pos = node[-1]
      local args = node[3][2]
      local is_element = name ~= "text" and name ~= "raw"
      local ops = { }
      local writes = { }
      local slots = { }
      local has_attributes = false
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
        elseif first ~= nil then
          if not (is_truthy(first)) then
            return nil
          end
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
              local value = literal_value(arg)
              if value then
                table.insert(writes, {
                  "static",
                  name == "raw" and value or escape(value)
                })
                _continue_0 = true
                break
              end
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
                elseif k == 1 and guard then
                  force = not is_node(node, "ref")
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
      for _index_0 = 1, #writes do
        local op = writes[_index_0]
        do
          local nodes = (op[1] == "escaped" or op[1] == "raw") and op[2]
          if nodes then
            op[4] = nodes.extra
            nodes.extra = nil
          end
        end
        table.insert(ops, op)
      end
      self.lowered_count = self.lowered_count + 1
      return ops
    end,
    emit = function(self, ops, pos)
      local merged = { }
      for _index_0 = 1, #ops do
        local op = ops[_index_0]
        local last = merged[#merged]
        if op[1] == "static" and last and last[1] == "static" then
          local _update_0 = 2
          last[_update_0] = last[_update_0] .. op[2]
        else
          table.insert(merged, {
            unpack(op)
          })
        end
      end
      local buffer_calls = 0
      for _index_0 = 1, #merged do
        local op = merged[_index_0]
        if not (op[1] == "eval") then
          buffer_calls = buffer_calls + 1
        end
      end
      local self_buffer = {
        "self",
        "_buffer",
        [-1] = pos
      }
      local buffer
      if buffer_calls > 1 then
        buffer = {
          "ref",
          self:temp_name(),
          [-1] = pos
        }
      else
        buffer = self_buffer
      end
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
      if not (buffer == self_buffer) then
        table.insert(out, {
          "assign",
          {
            buffer
          },
          {
            self_buffer
          },
          [-1] = pos
        })
      end
      for _index_0 = 1, #merged do
        local op = merged[_index_0]
        table.insert(out, (function()
          local _exp_0 = op[1]
          if "static" == _exp_0 then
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
                call("hold", {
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
          elseif "escaped" == _exp_0 or "raw" == _exp_0 then
            local write
            if op[4] then
              write = call(op[1] == "raw" and "write_held" or "write_escaped_held", {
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
      end
      if #out == 1 and out[1][1] == "chain" then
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
    blocks = function(self, ops)
      for _index_0 = 1, #ops do
        local op = ops[_index_0]
        local _exp_0 = op[1]
        if "eval" == _exp_0 then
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
      end
    end,
    statements = function(self, stms)
      if not (type(stms) == "table") then
        return stms
      end
      local out = { }
      local pending, pending_pos
      local flush
      flush = function()
        if pending then
          table.insert(out, self:emit(pending, pending_pos))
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
          self:blocks(ops)
          if pending and self:count_temps(pending) + self:count_temps(ops) + 1 > self.temp_budget then
            flush()
          end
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
      flush()
      return out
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
              self:function_body(value)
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
    __init = function(self, bound_names, used_names)
      self.bound_names, self.used_names = bound_names, used_names
      self.temp_count = 0
      self.lowered_count = 0
      self.temp_budget = 0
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
local optimize
optimize = function(tree, opts)
  local bound_names = collect_bound_names(tree)
  if opts and opts.skip then
    local _list_0 = opts.skip
    for _index_0 = 1, #_list_0 do
      local name = _list_0[_index_0]
      bound_names[name] = true
    end
  end
  local lowering = Lowering(bound_names, collect_used_names(tree))
  for _index_0 = 1, #tree do
    local stm = tree[_index_0]
    if is_node(stm, "class") and type(stm[3]) == "table" and stm[3][1] then
      lowering:class_body(stm[4])
    end
  end
  return tree, lowering.lowered_count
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
