# Hush hide rules (rules.json)

Instagram changes its web pages often. `rules.json` lets Hush hide a new
suggestions block or block a new feed page without an app update. It is
**data only**: CSS selectors, short heading texts and path prefixes. It never
contains code, and the app never runs anything it downloads.

- Bundled copy: `Hush/Resources/rules.json` (used when there is no network).
- Published copy: `docs/rules.json`, served by GitHub Pages at
  https://tony-tankoy-bonki.github.io/InstaHush/rules.json
- Keep the two files identical (a test checks this).

The built-in rules live in `hush.js`. Remote rules only **add** to them. They
can't switch anything off.

## Schema (version 1)

```json
{
  "version": 1,
  "hideSelectors": ["div[data-testid=\"suggested\"]"],
  "hideHeadings": ["Suggested for you"],
  "blockPaths": ["/reels/"]
}
```

| Field | What it does | Limits |
|---|---|---|
| `version` | Must be the number `1`. Anything else and the whole file is ignored. | |
| `hideSelectors` | CSS selectors for blocks to hide. | At most 50, each up to 200 characters. No `{ } < ; @ \`, no comments or line breaks, brackets and quotes balanced. Each must name an attribute, id or class, and must parse. |
| `hideHeadings` | Exact short texts (like "Suggested for you"). The block around the heading is hidden, the same way Hush hides suggestions. | At most 30, each 3 to 60 characters and two words or more. Case doesn't matter. |
| `blockPaths` | Path prefixes that never open (and whose links are hidden). | At most 20. Must start with `/`, only `A-Z a-z 0-9 / _ -`. End them with `/`. |

Each entry is checked on its own. A bad entry is skipped and the rest still
apply. Entries past the limit are ignored.

## What a rule can never do

These checks run in `hush.js` on every page, whatever the file says:

- Never hide `html`, `body`, `main` or `[role=main]`, or any block that holds
  them, a post (`article`), a link to Messages, a chat row, or a text box.
  Selectors that name these are refused outright.
- Never touch Messages: on `/direct/` pages remote rules are switched off, and
  chat rows (`[role=row]`, `[role=grid]`) are never hidden anywhere.
- Never block home (`/`), Messages (`/direct/`), login (`/accounts/`,
  `/challenge/`), a single reel or post someone sends you (`/reel/`, `/p/`) or
  a story (`/stories/`). A prefix of these (like `/d`) is refused too.
- A selector that matches more than 30 elements on a page is too broad. It's
  dropped for the rest of the session.

## Publishing a change

1. Edit `docs/rules.json` and copy it to `Hush/Resources/rules.json`.
2. Run the tests: `node --test Tests/js/*.test.js` (validation and the
   "identical files" check) and the layout tests.
3. Merge to `main`. GitHub Pages serves the new file within a few minutes.

## Privacy

Fetching `rules.json` is a plain GET for a static file. Hush sends no account
data, no usernames, no identifiers and no usage data with it, and the file
can't ask for any.
