"""Expand the ca65 source subset used by IffyDOS into ordinary assembly.

This module expands source directives only. It does not assemble instructions,
choose addresses, or read object files. Unknown relocatable expressions remain
in the output for the destination assembler and linker.
"""
from dataclasses import dataclass
from pathlib import Path
import re


class ExpansionError(ValueError):
    """The supplied source needs an unsupported or invalid expansion."""


class UnknownSymbol(ExpansionError):
    pass


_TOKEN = re.compile(
    r"\s*(\$[0-9a-fA-F]+|0[xX][0-9a-fA-F]+|%[01]+|[0-9]+|"
    r"'(?:[^'\\]|\\.)'|\.(?:defined|and|or|not|xor|mod)\b|"
    r"[A-Za-z_@][A-Za-z0-9_@.]*|<<|>>|<=|>=|<>|!=|==|&&|\|\||"
    r"[()+\-*/%&|^~!<>=])"
)
_IDENTIFIER = re.compile(r"[A-Za-z_@][A-Za-z0-9_@.]*")
_BINARY_PRECEDENCE = {
    ".or": 10, "||": 10, ".xor": 15, ".and": 20, "&&": 20,
    "=": 30, "==": 30, "!=": 30, "<>": 30, "<": 30, ">": 30,
    "<=": 30, ">=": 30, "|": 40, "^": 45, "&": 50,
    "<<": 55, ">>": 55, "+": 60, "-": 60,
    "*": 70, "/": 70, "%": 70, ".mod": 70,
}


class _Expression:
    def __init__(self, expression, values, names):
        self.tokens = []
        position = 0
        expression = expression.strip()
        while position < len(expression):
            match = _TOKEN.match(expression, position)
            if not match:
                raise ExpansionError(f"Unsupported expression {expression!r}")
            self.tokens.append(match[1])
            position = match.end()
        self.index = 0
        self.values = values
        self.names = names

    def take(self):
        if self.index == len(self.tokens):
            raise ExpansionError("Incomplete expression")
        token = self.tokens[self.index]
        self.index += 1
        return token

    def calculate(self, minimum=0):
        token = self.take()
        if token in ("+", "-", "~", "!", ".not", "<", ">"):
            value = self.calculate(80)
            if token == "-":
                left = -value
            elif token == "~":
                left = ~value
            elif token in ("!", ".not"):
                left = int(not value)
            elif token == "<":
                left = value & 255
            elif token == ">":
                left = (value >> 8) & 255
            else:
                left = value
        elif token == "(":
            left = self.calculate()
            if self.take() != ")":
                raise ExpansionError("Unbalanced expression")
        elif token == ".defined":
            if self.take() != "(":
                raise ExpansionError("Expected .defined(symbol)")
            left = int(self.take() in self.names)
            if self.take() != ")":
                raise ExpansionError("Expected .defined(symbol)")
        elif token.startswith("$"):
            left = int(token[1:], 16)
        elif token.startswith("%"):
            left = int(token[1:], 2)
        elif token.startswith("'"):
            literal = token[1:-1]
            if literal.startswith("\\"):
                literal = {"\\n": "\n", "\\r": "\r", "\\t": "\t",
                           "\\\\": "\\", "\\'": "'"}.get(literal, literal)
            if len(literal) != 1:
                raise ExpansionError(f"Unsupported character literal {token}")
            left = ord(literal)
        elif token[0].isdigit():
            left = int(token, 16 if token.lower().startswith("0x") else 10)
        else:
            if token not in self.values:
                raise UnknownSymbol(f"Unresolved expansion symbol {token}")
            left = self.values[token]
        while self.index < len(self.tokens):
            operator = self.tokens[self.index]
            precedence = _BINARY_PRECEDENCE.get(operator, -1)
            if precedence < minimum:
                break
            self.index += 1
            right = self.calculate(precedence + 1)
            if operator == "+":
                left += right
            elif operator == "-":
                left -= right
            elif operator == "*":
                left *= right
            elif operator == "/":
                if not right:
                    raise ExpansionError("Division by zero")
                left = (abs(left) // abs(right)) * (-1 if (left < 0) != (right < 0) else 1)
            elif operator in ("%", ".mod"):
                left %= right
            elif operator == "<<":
                left <<= right
            elif operator == ">>":
                left >>= right
            elif operator == "&":
                left &= right
            elif operator == "^":
                left ^= right
            elif operator == "|":
                left |= right
            elif operator in ("=", "=="):
                left = int(left == right)
            elif operator in ("!=", "<>"):
                left = int(left != right)
            elif operator == "<":
                left = int(left < right)
            elif operator == ">":
                left = int(left > right)
            elif operator == "<=":
                left = int(left <= right)
            elif operator == ">=":
                left = int(left >= right)
            elif operator in (".and", "&&"):
                left = int(bool(left) and bool(right))
            elif operator in (".or", "||"):
                left = int(bool(left) or bool(right))
            elif operator == ".xor":
                left = int(bool(left) != bool(right))
        return left

    def value(self):
        value = self.calculate()
        if self.index != len(self.tokens):
            raise ExpansionError(f"Unexpected token {self.tokens[self.index]!r}")
        return value


def _parts(text):
    """Split comma-separated operands, retaining quoted commas and parentheses."""
    result, start, depth, quote, escape = [], 0, 0, None, False
    for index, character in enumerate(text):
        if quote:
            if escape:
                escape = False
            elif character == "\\":
                escape = True
            elif character == quote:
                quote = None
        elif character in ('"', "'"):
            quote = character
        elif character == "(":
            depth += 1
        elif character == ")":
            depth -= 1
        elif character == "," and depth == 0:
            result.append(text[start:index].strip())
            start = index + 1
    result.append(text[start:].strip())
    return result


def _code_comment(text):
    quote, escape = None, False
    for index, character in enumerate(text):
        if quote:
            if escape:
                escape = False
            elif character == "\\":
                escape = True
            elif character == quote:
                quote = None
        elif character in ('"', "'"):
            quote = character
        elif character == ";":
            return text[:index], text[index:]
    return text, ""


def _replace(text, names):
    """Substitute identifier tokens outside quoted data and comments."""
    code, comment = _code_comment(text)
    result, start, quote, escape = [], 0, None, False
    for index, character in enumerate(code):
        if quote:
            if escape:
                escape = False
            elif character == "\\":
                escape = True
            elif character == quote:
                quote = None
                result.append(code[start:index+1])
                start = index + 1
        elif character in ('"', "'"):
            result.append(_IDENTIFIER.sub(lambda match: str(names.get(match[0], match[0])), code[start:index]))
            quote, start = character, index
    tail = code[start:]
    result.append(tail if quote else _IDENTIFIER.sub(lambda match: str(names.get(match[0], match[0])), tail))
    return "".join(result) + comment


@dataclass(frozen=True)
class _Line:
    text: str
    path: Path
    number: int


@dataclass
class _Macro:
    arguments: list[str]
    body: list[_Line]


class _Expander:
    def __init__(self, include_dirs, defines):
        self.include_dirs = [Path(path).resolve() for path in include_dirs]
        self.values = dict(defines)
        self.names = set(defines)
        self.mutable = {}
        self.macros = {}
        self.unique = 0
        self.output = []
        self.include_stack = []
        self.calls = 0

    def value(self, expression):
        return _Expression(expression, self.values, self.names | self.macros.keys()).value()

    def formatted_identifiers(self, line):
        # The receiver creates word_gap_0..7 labels inside a repeat. Only the
        # numeric identifier format used by these sources is accepted.
        pattern = r'\.ident\s*\(\s*\.sprintf\s*\(\s*"([A-Za-z_][A-Za-z0-9_]*%u[A-Za-z0-9_]*)"\s*,\s*([^()]*)\)\s*\)'
        code, comment = _code_comment(line)
        return re.sub(pattern, lambda match: match[1].replace("%u", str(self.value(match[2]))), code) + comment

    @staticmethod
    def directive(line, bindings):
        code = _code_comment(_replace(line.text, bindings))[0].strip()
        if not code:
            return "", ""
        fields = code.split(None, 1)
        return fields[0].lower(), fields[1] if len(fields) == 2 else ""

    def block(self, lines, start, begin, end, bindings):
        depth = 1
        for index in range(start, len(lines)):
            command, _ = self.directive(lines[index], bindings)
            if command == begin:
                depth += 1
            elif command == end:
                depth -= 1
                if not depth:
                    return lines[start:index], index + 1
        raise ExpansionError(f"Missing {end}")

    def conditional(self, lines, index, bindings):
        command, expression = self.directive(lines[index], bindings)
        clauses = [(command, expression, index+1)]
        endings, depth = [], 1
        for cursor in range(index+1, len(lines)):
            nested, argument = self.directive(lines[cursor], bindings)
            if nested in (".if", ".ifdef", ".ifndef"):
                depth += 1
            elif nested == ".endif":
                depth -= 1
                if not depth:
                    endings.append(cursor)
                    break
            elif depth == 1 and nested in (".elseif", ".else"):
                endings.append(cursor)
                clauses.append((nested, argument, cursor+1))
        else:
            raise ExpansionError("Missing .endif")
        for (kind, condition, start), stop in zip(clauses, endings):
            if kind == ".else":
                selected = True
            elif kind in (".ifdef", ".ifndef"):
                selected = condition in (self.names | self.macros.keys())
                if kind == ".ifndef":
                    selected = not selected
            else:
                selected = bool(self.value(condition))
            if selected:
                self.process(lines[start:stop], bindings)
                break
        return cursor+1

    def read(self, path):
        path = path.resolve()
        if path in self.include_stack:
            raise ExpansionError(f"Recursive include of {path}")
        self.include_stack.append(path)
        try:
            lines = [_Line(line, path, index) for index, line in enumerate(path.read_text(encoding="utf-8-sig").splitlines(), 1)]
            self.process(lines, {})
        finally:
            self.include_stack.pop()

    def macro(self, name, arguments, bindings):
        macro = self.macros[name]
        actual = _parts(arguments) if arguments.strip() else []
        if len(actual) != len(macro.arguments):
            raise ExpansionError(f"Macro {name} expects {len(macro.arguments)} arguments, got {len(actual)}")
        self.unique += 1
        local = dict(bindings)
        local.update(zip(macro.arguments, actual))
        for line in macro.body:
            command, argument = self.directive(line, {})
            if command == ".local":
                for symbol in _parts(argument):
                    local[symbol] = f"__exp_{self.unique}_{symbol}"
        self.calls += 1
        if self.calls > 64:
            raise ExpansionError("Macro expansion nested more than 64 times")
        try:
            self.process(macro.body, local)
        finally:
            self.calls -= 1

    def emit(self, line):
        if len(self.output) >= 1_000_000:
            raise ExpansionError("Expanded source exceeds one million lines")
        self.output.append(line)

    def ordinary(self, line):
        code, comment = _code_comment(line)
        # A macro invocation can follow a label, as in crc_table_lo: crc_table.
        label = re.match(r"^(\s*(?:[A-Za-z_@][A-Za-z0-9_@.]*|):)(.*)$", code)
        if label:
            self.emit(label[1])
            code = label[2]
            if not code.strip():
                if comment:
                    self.emit(comment)
                return
        stripped = code.strip()
        if not stripped:
            self.emit(code+comment)
            return
        fields = stripped.split(None, 1)
        first, tail = fields[0], fields[1] if len(fields) == 2 else ""
        if first in self.macros:
            if comment:
                self.emit(comment)
            self.macro(first, tail.strip(), {})
            return
        assignment = re.match(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*(=|\.set\b)\s*(.*?)\s*$", code)
        if assignment:
            name, operation, expression = assignment.groups()
            self.names.add(name)
            try:
                value = self.value(expression)
            except UnknownSymbol:
                if operation == ".set":
                    raise
                self.values.pop(name, None)
            else:
                self.values[name] = value
                if operation == ".set":
                    self.mutable[name] = str(value)
            if operation == ".set":
                return
        code = _replace(code, self.mutable)
        data = re.match(r"^(\s*\.byte\s+)(.*)$", code, re.IGNORECASE)
        if data:
            operands = []
            for operand in _parts(data[2]):
                if operand.startswith('"'):
                    operands.append(operand)
                    continue
                try:
                    operands.append(str(self.value(operand)))
                except UnknownSymbol:
                    operands.append(operand)
            code = data[1] + ", ".join(operands)
        self.emit(code + comment)

    def process(self, lines, bindings):
        index = 0
        while index < len(lines):
            line = lines[index]
            try:
                command, argument = self.directive(line, bindings)
                if command in (".if", ".ifdef", ".ifndef"):
                    index = self.conditional(lines, index, bindings)
                    continue
                if command == ".macro":
                    declaration = argument.split(None, 1)
                    name = declaration[0]
                    arguments = _parts(declaration[1]) if len(declaration) == 2 else []
                    body, index = self.block(lines, index+1, ".macro", ".endmacro", bindings)
                    self.macros[name] = _Macro(arguments, body)
                    continue
                if command == ".repeat":
                    arguments = _parts(argument)
                    count = self.value(arguments[0])
                    if not 0 <= count <= 65536:
                        raise ExpansionError(f"Invalid repeat count {count}")
                    body, index = self.block(lines, index+1, ".repeat", ".endrepeat", bindings)
                    for iteration in range(count):
                        nested = dict(bindings)
                        if len(arguments) > 1:
                            nested[arguments[1]] = str(iteration)
                        self.process(body, nested)
                    continue
                if command == ".include":
                    match = re.fullmatch(r'"([^"\r\n]+)"', argument)
                    if not match:
                        raise ExpansionError("Expected quoted include path")
                    candidates = [line.path.parent/match[1]] + [directory/match[1] for directory in self.include_dirs]
                    path = next((path for path in candidates if path.is_file()), None)
                    if path is None:
                        raise ExpansionError(f"Include not found: {match[1]}")
                    self.read(path)
                elif command == ".local":
                    pass
                elif command in (".else", ".elseif", ".endif", ".endmacro", ".endrepeat"):
                    raise ExpansionError(f"Unexpected {command}")
                else:
                    self.ordinary(self.formatted_identifiers(_replace(line.text, bindings)))
                index += 1
            except (ExpansionError, ZeroDivisionError, RecursionError) as error:
                raise ExpansionError(f"{line.path}:{line.number}: {error}") from error


def expand(source: Path, include_dirs: list[Path], defines: dict[str, int]) -> list[str]:
    """Return expanded source, keeping labels and layout for the next assembler.

    Macro-local symbols receive a unique ``__exp_`` prefix. The converter that
    resolves ca65 ``@`` labels should keep the surrounding cheap-label scope
    across these generated labels. Ordinary labels, anonymous labels and
    relocatable expressions are otherwise unchanged. ``defines`` selects the
    expansion paths. A define still referenced in an instruction operand must
    also be supplied to the destination assembler or its source wrapper.
    """
    processor = _Expander(include_dirs, defines)
    processor.read(Path(source))
    return processor.output
