# runes-crush

Pure-Crush rune streams: parse, check, and run read-only code runes from
Crush programs. A library capsule implementing the
[nixpt/code-runes](https://github.com/nixpt/code-runes) v0.2.0 grammar
(11 core intents + 10 code-pack intents) in Crush itself, so runes are
runnable code without leaving the language.

Status: **v0.1.1** — dual-compatible string units (byte units on 0.13.0, char units on 0.14+), verified on both
as `runes`.

## Examples

Library use from a Crush program:

```crush
import runes { runes_run }

fn main() {
    let out = runes_run("[DEF:symbol=parse_line]\n[GREP:pattern=TODO:max=10]", ".")
    print(out)
    return
}
```

```sh
crush-run run -L src -L <text-crush/src> --fs --fs-root <repo> \
  --max-steps 50000000 prog.crush
```

CLI batch (stream on stdin, upstream `code-runes run` output):

```sh
printf '[LIST]\n[DEF:symbol=parse_line]\n[READ:span0=notes.txt]\n' | \
  crush-run run -L src -L <text-crush/src> --fs --fs-root <repo> \
  --max-steps 50000000 src/cli.crush -- --root .
```

Check a stream before running it:

```crush
import runes { runes_check, runes_parse }

fn main() {
    let errors = runes_check("[GREP:max=5:pattern=parse]")
    print(errors)
    // ["1: lint [GREP:max=5:pattern=parse] -- pattern: out of canonical order ..."]
    let ops = runes_parse("[PLAN:goal=ship:step0=grammar]")
    print(ops[0]["lists"]["step"])
    return
}
```

## API

- `runes_parse(stream)` — list of op maps
  `{intent, fields, lists, line}` with percent-decoded values, or
  `{error: "N: <reason>"}` on the first grammar error. Grammar-level
  only; canonical order and required fields are `runes_check`'s job.
- `runes_check(stream)` — list of error strings in upstream `check`
  format (`N: error: ...` / `N: lint [LINE] -- key: ...`), empty when
  valid. Economy notes are not included.
- `runes_run(stream, root)` — output string in upstream
  `code-runes run` format. Executes READ, GREP, DEF, REFS, LIST,
  OUTLINE; EDIT/TEST/WORK/REPORT and the 11 core intents are not-run,
  exactly as upstream.
- `runes_run_report(stream, root)` — `{output, errors}`; the CLI uses
  it for its exit code (0 = all ok/not-run, 1 = any error, upstream
  behavior).

`root` is relative to the `--fs-root` sandbox the program runs under.
Paths are jailed under it: `..` and absolute paths are refused, hidden
entries and `target`/`node_modules`/`dist`/`build`/`__pycache__` are
skipped in walks, and reads cap at 400 lines unranged / 2 MiB per file,
matching upstream defaults.

## Capabilities

Exactly `--fs: fs.exists, fs.is_file, fs.list, fs.read` (audited in
`run-tests.sh`). Depends on the `text` capsule (regex) — zero caps.
No writes, no network, no processes.

## String units: dual compatibility

Crush 0.13.0 indexes strings by bytes (`len` / `str.index_of` /
`str.substring`) while `str.char_at` counts chars. crush-ast's
Unreleased changelog switches those to char units. This capsule
probes the host at runtime (`len` of a known 2-byte char) and
routes the few unit-mixing sites through char-level helpers, so
behavior — including the upstream 200-**byte** line clip and the
2 MiB file limit, both kept in bytes — is identical on either.
No version sniffing, and no `str.byte_len` (absent on 0.13.0).

## Known divergences from upstream

Verified byte-identical against the reference binary on the fixture
streams in `tests/fixtures/streams/`; these are the deliberate gaps:

- **Binary detection is by extension.** A failed capability call is
  fatal in Crush 0.13.0 (try/catch does not catch it), and `fs.read`
  of non-UTF-8 content aborts the whole program — so binary files
  cannot be probed by reading. Known binary extensions are refused
  unread (`binary (not UTF-8)`); a text file with a binary extension
  is refused too, and a binary file with a text extension will abort
  the run instead of erroring one rune. Upstream detects content.
- **Escaping symlinks abort.** `fs.exists`/`fs.is_file` on a symlink
  that leaves the sandbox root is a fatal cap failure in 0.13.0.
  Upstream refuses such paths per-rune. Keep escaping symlinks out of
  the tree (or out of the sandbox root's reach).
- **GREP regex is the text-crush subset**: no `\b`, `{m,n}`, `(?i)`,
  backreferences, or lookaround. `(?:...)` and lazy quantifiers are
  translated away (match-neutral for search). A bad pattern's error
  wording is text-crush's, not Rust regex's.
- **Oversized files are read before refusal.** No byte-size cap is
  declared, so the 2 MiB check happens after `fs.read`; the error
  message and byte count match upstream for UTF-8 files.
- **REFS/DEF word boundaries approximate Unicode `\w`.** Upstream uses
  the regex crate's Unicode `\b`; the Crush side treats ASCII word
  chars plus the common letter blocks (Latin, Greek, Cyrillic,
  Hebrew, Arabic, kana, CJK, Hangul) as word chars and everything
  else (emoji, em-dash, punctuation) as non-word. Combining marks and
  exotic scripts may differ. Non-ASCII content otherwise matches
  upstream byte for byte, including the 200-byte line clip backing
  off to a char boundary (see `tests/fixtures/streams/unicode.runes`).
- **`runes_check` omits economy notes** (`note:` lines); errors only.
- **DEF/OUTLINE are token-based**, mirroring upstream's modifier +
  kind-keyword + symbol-boundary heuristic without a regex. Exotic
  forms upstream's regex catches (e.g. `extern "C" fn`) match
  upstream's misses in most cases, but the two are not proven equal
  beyond the fixture tree.
- **Performance**: interpreted walk + per-line regex. Fine for small
  trees; the Rust executor wins on large repos.

## Tests

```sh
bash run-tests.sh
```

Capability audit, crush-test suite, byte-identical fixture diffs
against the reference `code-runes` binary, and `crush-pkg check`.
Expects sibling checkouts (`../crush-bin`, `../text-crush`,
`../crush-test`, `../bin/code-runes`) or the env overrides named in
the script.

## License

MIT or Apache-2.0, at your option.
