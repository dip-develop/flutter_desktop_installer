/// Desktop Entry spec v1.5 value-escaping helpers (see the "Escaping"
/// section of https://specifications.freedesktop.org/desktop-entry-spec/
/// desktop-entry-spec-1.5.html).
///
/// Per the spec, `Name`/`Icon` values have NO quoting mechanism: they are
/// raw strings that are neither wrapped in quotes nor quote-escaped — only
/// the general escapes (`\`, `\n`, `\t`, `\r`) apply. `Exec` arguments are
/// wrapped in literal double quotes ONLY when the value contains reserved
/// characters, and the quoting-rule escapes run AFTER general escaping.
library;

/// General escaping for a desktop entry value: the backslash is doubled,
/// then carriage-return, newline and tab characters become the literal
/// `\r`, `\n`, `\t` escape sequences. No wrapping, no quote-escaping.
///
/// Backslash doubling comes first so the backslashes introduced by the
/// control-character escapes are not themselves re-doubled.
String desktopValue(String value) => value
    .replaceAll(r'\', r'\\')
    .replaceAll('\r', r'\r')
    .replaceAll('\n', r'\n')
    .replaceAll('\t', r'\t');

/// Reserved characters that force Exec quoting per spec v1.5: space, tab,
/// newline, `"`, `'`, `\`, `>`, `<`, `~`, `|`, `&`, `;`, `$`, `*`, `?`, `#`,
/// `(`, `)`, backtick.
const _reservedChars = [
  ' ',
  '\t',
  '\n',
  '"',
  "'",
  r'\',
  '>',
  '<',
  '~',
  '|',
  '&',
  ';',
  r'$',
  '*',
  '?',
  '#',
  '(',
  ')',
  '`',
];

/// If [value] contains none of the reserved characters, returns it unchanged
/// (no wrapping). Otherwise, control characters (CR, LF, TAB) are escaped
/// first (`\r`/`\n`/`\t`), then each reserved/quoting character — backslash,
/// double-quote, backtick and dollar — is escaped exactly once, non-recursively
/// (per Desktop Entry spec v1.5 section 7), and the result is wrapped in `"`.
String desktopExecArg(String value) {
  if (!_reservedChars.any(value.contains)) {
    return value;
  }
  final escaped = value
      .replaceAll('\r', r'\r')
      .replaceAll('\n', r'\n')
      .replaceAll('\t', r'\t');
  final quoted = escaped
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('`', r'\`')
      .replaceAll(r'$', r'\$');
  return '"$quoted"';
}
