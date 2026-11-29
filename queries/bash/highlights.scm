; Bash (eigene Query fuer Neovim-Captures)
(word) @variable.parameter
(command_name (word) @function.call)
((command_name (word) @function.builtin)
 (#any-of? @function.builtin "cd" "echo" "printf" "read" "source" "exit" "return" "set" "shift" "test" "eval" "exec"
  "trap" "wait" "alias" "unalias" "type" "command" "builtin" "getopts" "pwd" "true" "false" "mapfile" "readarray"))
(function_definition name: (word) @function)
(variable_name) @variable
(special_variable_name) @variable.builtin
(simple_expansion "$" @punctuation.special)
(expansion ["${" "}"] @punctuation.special)
(command_substitution ["$(" ")" "`"] @punctuation.special)
(comment) @comment
[(string) (raw_string) (ansi_c_string) (heredoc_body) (heredoc_start) (heredoc_end)] @string
(string (simple_expansion) @variable)
(number) @number
(file_descriptor) @number
(regex) @string.regexp
(test_operator) @operator
(concatenation (word) @variable.parameter)
["&&" "||" "|" "|&" "&" ">" ">>" "<" "<<" "<<<" ">&" "&>" "&>>" "=" "+=" "==" "!=" "=~" "!"] @operator
[";" ";;" "(" ")" "[" "]" "[[" "]]" "{" "}" "((" "))"] @punctuation.bracket
["if" "then" "else" "elif" "fi" "case" "esac"] @keyword.conditional
["for" "while" "until" "do" "done" "select" "in"] @keyword.repeat
["function"] @keyword.function
["declare" "local" "export" "readonly" "unset" "typeset"] @keyword
