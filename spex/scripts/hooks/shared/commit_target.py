#!/usr/bin/env python3
"""commit_target.py - Which checkout does a shell command commit to?

Used by the verification reminder: pretool-gate.py imports it, verify-gate.sh
runs it. Both hooks have to give the same answer, so the parser exists once.

    commit_target.py [<session-dir>] < command

Prints three lines and exits 0:
    kind    none     no commit, or its checkout cannot be determined: no reminder
            session  the session's directory decides
            target   the checkout in the next line decides
    dir     absolute top level of the checkout (empty unless kind is target)
    stages  true when the command itself stages changes for that commit

A command it cannot parse counts as a commit in the session's directory when it
contains "git commit", as it did before this helper existed.
"""
import os
import re
import shlex
import subprocess
import sys

PLAIN_COMMIT_RE = re.compile(r'\bgit\s+commit(?![\w-])')
PLAIN_ADD_RE = re.compile(r'\bgit\s+add(?![\w-])')
PLAIN_ALL_RE = re.compile(
    r'\bgit\s+commit(?![\w-])[^;&|]*\s(-[a-zA-Z]*a[a-zA-Z]*|--all)(?![\w-])')

HEREDOC_RE = re.compile(r'(?<!<)<<(-?)[ \t]*\\?([\'"]?)([\w.+-]+)\2')
PUNCTUATION = '();<>|&\n'
# Stand-ins from the private use area for punctuation inside of quotes
_HIDE = {char: chr(0xE000 + ord(char)) for char in PUNCTUATION}
_SHOW = {0xE000 + ord(char): char for char in PUNCTUATION}
# The same for characters that the shell expands, but not inside of quotes. They
# stay hidden until _literal() has looked for the ones that it does expand.
_QUOTED = {char: chr(0xE100 + ord(char)) for char in '$`*?[{~'}
_UNQUOTED = {0xE100 + ord(char): char for char in _QUOTED}
REDIRECTION_RE = re.compile(r'^(>>?|<<?<?-?|[<>]&|&>>?|>\||<>)$')

# git's global options that take the next word as their value
GIT_VALUE_OPTIONS = ('-c', '--namespace', '--config-env', '--exec-path', '--attr-source')
# Options of `git commit` that take the next word as their value
COMMIT_VALUE_SHORT = 'mFCct'
COMMIT_VALUE_LONG = (
    '--message', '--file', '--reuse-message', '--reedit-message', '--template',
    '--author', '--date', '--fixup', '--squash', '--cleanup', '--trailer',
    '--pathspec-from-file',
)


def _strip_heredocs(command):
    """Remove the bodies of here documents. They are data, not commands."""
    lines = command.split('\n')
    kept = []
    i = 0
    while i < len(lines):
        line = lines[i]
        kept.append(line)
        i += 1
        for dash, _quote, word in HEREDOC_RE.findall(line):
            for end in range(i, len(lines)):
                text = lines[end].lstrip('\t') if dash else lines[end]
                if text == word:
                    i = end + 1
                    break
    return '\n'.join(kept)


def _prepare(command):
    """Remove comments and line continuations, and hide the punctuation of quoted
    text from the splitter. An apostrophe in a comment is not a quote, and a
    quoted ";" separates nothing."""
    kept = []
    quote = ''
    i = 0
    while i < len(command):
        char = command[i]
        if char == '\\' and quote != "'" and i + 1 < len(command):
            follow = command[i + 1]
            if follow == '\n':
                kept.append('' if quote else ' ')
            elif follow in PUNCTUATION:
                kept.append((char if quote else '') + _HIDE[follow])
            elif follow in _QUOTED and (not quote or follow in '$`'):
                kept.append(_QUOTED[follow])
            else:
                kept.append(char + follow)
            i += 2
            continue
        if quote:
            if char == quote:
                quote = ''
            elif quote == "'" or char not in '$`':  # "$x" is still expanded
                char = _QUOTED.get(char, char)
            char = _HIDE.get(char, char)
        elif char in '\'"':
            quote = char
        elif char == '#' and (i == 0 or command[i - 1] in ' \t\r' + PUNCTUATION):
            end = command.find('\n', i)
            if end < 0:
                break
            i = end
            continue
        kept.append(char)
        i += 1
    return ''.join(kept)


def _segments(command):
    """Split a command into [(words, separator after them)]. Raises ValueError
    when the quotes do not match."""
    command = _prepare(_strip_heredocs(command))
    lexer = shlex.shlex(command, posix=True, punctuation_chars=PUNCTUATION)
    lexer.whitespace = ' \t\r'  # a newline separates commands
    lexer.whitespace_split = True
    lexer.commenters = ''  # comments are gone; the default would drop a newline too
    segments = []
    words = []
    skip_word = False
    for token in lexer:
        if token and not token.strip(PUNCTUATION):
            if REDIRECTION_RE.match(token):
                skip_word = True
                if words and words[-1].isdigit():
                    words.pop()  # the 2 of 2>file
                continue
            skip_word = False
            separator = token.strip('\n')
            if words or separator:  # keep a leading "(": no cd comes first then
                segments.append((words, separator))
            words = []
        elif skip_word:
            skip_word = False
        else:
            words.append(token.translate(_SHOW))
    if words:
        segments.append((words, ''))
    return segments


def _literal(path):
    """The path with ~ expanded, or None when only the shell knows its value."""
    if not path or re.search(r'[$`*?\[{]', path):
        return None
    if path.startswith('~'):
        path = os.path.expanduser(path)
        if path.startswith('~'):
            return None
    return path.translate(_UNQUOTED)


def _git_call(words):
    """Parse one segment. Returns (subcommand, its arguments, -C values, whether
    --git-dir or --work-tree is used), or None when it does not call git."""
    for start, word in enumerate(words):
        if os.path.basename(word) in ('git', 'git.exe'):
            break
    else:
        return None
    paths = []
    other_dir = False
    i = start + 1
    while i < len(words):
        word = words[i]
        if word == '-C':
            i += 1
            if i < len(words) and words[i]:  # git ignores an empty -C
                paths.append(words[i])
        elif word in ('--git-dir', '--work-tree'):
            other_dir = True
            i += 1
        elif word.startswith(('--git-dir=', '--work-tree=')):
            other_dir = True
        elif word in GIT_VALUE_OPTIONS:
            i += 1
        elif not word.startswith('-'):
            return word, words[i + 1:], paths, other_dir
        i += 1
    return None


def _commits_all(args):
    """True for `git commit -a`, also inside of -am and similar."""
    i = 0
    while i < len(args):
        arg = args[i]
        if arg == '--':
            return False
        if arg == '--all':
            return True
        if arg in COMMIT_VALUE_LONG:
            i += 1
        elif re.match(r'^-[A-Za-z]', arg):
            for pos, letter in enumerate(arg[1:], 1):
                if letter == 'a':
                    return True
                if letter in COMMIT_VALUE_SHORT:
                    if pos == len(arg) - 1:
                        i += 1  # the value is the next word
                    break
                if letter in 'Su':  # optional value, always attached
                    break
        i += 1
    return False


def _toplevel(path):
    """Top level of the checkout that contains the directory, or None."""
    try:
        result = subprocess.run(
            ['git', 'rev-parse', '--show-toplevel'],
            capture_output=True, text=True, cwd=path, timeout=5,
        )
    except Exception:
        return None
    top = result.stdout.rstrip('\r\n')
    if result.returncode != 0 or not top or '\n' in top:
        return None
    return os.path.abspath(top)


def _command_word(words):
    """The command of a segment, after assignments and shell keywords."""
    for word in words:
        if word in ('{', '!', 'then', 'do', 'else', 'if', 'while', 'until',
                    'builtin', 'command', 'time'):
            continue
        if not re.match(r'^[A-Za-z_]\w*=', word):
            return word
    return ''


def _leading_cd(segments):
    """The directory of a leading `cd <dir> &&`: '' without any cd, None when
    it cannot be determined."""
    cds = [i for i, (words, _) in enumerate(segments)
           if _command_word(words) in ('cd', 'pushd', 'popd')]
    if not cds:
        return ''
    words, separator = segments[0]
    if cds != [0] or words[0] != 'cd' or len(words) != 2 or separator != '&&':
        return None
    path = _literal(words[1])
    return None if path is None or path.startswith('-') else path


def _resolve(call, cd_dir, session_dir):
    """(kind, checkout) of one git call."""
    _, _, paths, other_dir = call
    if other_dir:
        return 'none', ''
    if not paths and not cd_dir:
        return 'session', ''
    # An unknown cd leaves no base for a relative path
    path = None if cd_dir is None else os.path.join(session_dir, cd_dir)
    for value in paths:
        value = _literal(value)
        if value is None or (path is None and not os.path.isabs(value)):
            return 'none', ''
        path = value if path is None else os.path.join(path, value)
    top = _toplevel(path)
    return ('target', top) if top else ('none', '')


def _fallback(command):
    """The answer from before this helper existed: plain patterns."""
    if not PLAIN_COMMIT_RE.search(command):
        return 'none', '', False
    stages = bool(PLAIN_ADD_RE.search(command) or PLAIN_ALL_RE.search(command))
    return 'session', '', stages


def commit_target(command, session_dir):
    """Return (kind, dir, stages) for the first commit in the command."""
    if 'git' not in command or 'commit' not in command:
        return 'none', '', False
    session_dir = os.path.abspath(session_dir or '.')
    try:
        segments = _segments(command)
    except ValueError:
        return _fallback(command)

    cd_dir = _leading_cd(segments) if segments else ''
    adds = []
    for words, _ in segments:
        call = _git_call(words)
        if call is None:
            continue
        if call[0] == 'add':
            adds.append(_resolve(call, cd_dir, session_dir))
        elif call[0] == 'commit':
            kind, top = _resolve(call, cd_dir, session_dir)
            if kind == 'none':
                return 'none', '', False
            stages = _commits_all(call[1]) or (kind, top) in adds
            if not stages and any(add[0] != 'none' for add in adds):
                # One of them names the checkout, the other one is in it
                own = top or _toplevel(session_dir)
                stages = own is not None and any(
                    (add_top or _toplevel(session_dir)) == own
                    for add_kind, add_top in adds if add_kind != 'none')
            return kind, top, stages
    return _fallback(command)


def main():
    session_dir = sys.argv[1] if len(sys.argv) > 1 else '.'
    kind, directory, stages = commit_target(sys.stdin.read(), session_dir)
    print(kind)
    print(directory)
    print('true' if stages else 'false')


if __name__ == '__main__':
    main()
