; Python (eigene Query fuer Neovim-Captures; Grundlage: tree-sitter-python queries/highlights.scm, MIT)
(identifier) @variable
((identifier) @type (#lua-match? @type "^[A-Z][a-z]"))
((identifier) @constant (#lua-match? @constant "^[A-Z][A-Z0-9_]+$"))
((identifier) @variable.builtin (#any-of? @variable.builtin "self" "cls"))

(attribute attribute: (identifier) @property)
(type (identifier) @type)
(keyword_argument name: (identifier) @variable.parameter)
(parameters (identifier) @variable.parameter)
(default_parameter name: (identifier) @variable.parameter)
(typed_parameter (identifier) @variable.parameter)
(typed_default_parameter name: (identifier) @variable.parameter)
(list_splat_pattern (identifier) @variable.parameter)
(dictionary_splat_pattern (identifier) @variable.parameter)
((parameters (identifier) @variable.builtin) (#any-of? @variable.builtin "self" "cls"))

(decorator) @attribute
(decorator (identifier) @attribute)
(decorator (attribute attribute: (identifier) @attribute))
(decorator (call function: (identifier) @attribute))

(call function: (identifier) @function.call)
(call function: (attribute attribute: (identifier) @function.method.call))
((call function: (identifier) @function.builtin)
 (#any-of? @function.builtin "abs" "all" "any" "ascii" "bin" "bool" "breakpoint" "bytearray" "bytes" "callable" "chr"
  "classmethod" "compile" "complex" "delattr" "dict" "dir" "divmod" "enumerate" "eval" "exec" "filter" "float" "format"
  "frozenset" "getattr" "globals" "hasattr" "hash" "help" "hex" "id" "input" "int" "isinstance" "issubclass" "iter"
  "len" "list" "locals" "map" "max" "memoryview" "min" "next" "object" "oct" "open" "ord" "pow" "print" "property"
  "range" "repr" "reversed" "round" "set" "setattr" "slice" "sorted" "staticmethod" "str" "sum" "super" "tuple" "type"
  "vars" "zip" "__import__"))

(function_definition name: (identifier) @function)
(class_definition name: (identifier) @type)
(class_definition superclasses: (argument_list (identifier) @type))

[(none) (true) (false)] @constant.builtin
(integer) @number
(float) @number.float
(comment) @comment
(string) @string
(escape_sequence) @string.escape
(interpolation "{" @punctuation.special "}" @punctuation.special)
(expression_statement (string) @string.documentation)

["(" ")" "[" "]" "{" "}"] @punctuation.bracket
["," "." ":" ";"] @punctuation.delimiter

["-" "-=" "!=" "*" "**" "**=" "*=" "/" "//" "//=" "/=" "&" "&=" "%" "%=" "^" "^=" "+" "->" "+=" "<" "<<" "<<="
 "<=" "=" ":=" "==" ">" ">=" ">>" ">>=" "|" "|=" "~" "@="] @operator
["and" "in" "is" "not" "or" "is not" "not in"] @keyword.operator

["def" "lambda"] @keyword.function
["class"] @keyword.type
["return" "yield"] @keyword.return
["if" "elif" "else" "match" "case"] @keyword.conditional
["for" "while" "break" "continue"] @keyword.repeat
["import" "from"] @keyword.import
["try" "except" "finally" "raise"] @keyword.exception
["as" "assert" "async" "await" "del" "global" "nonlocal" "pass" "with" "exec" "print"] @keyword
