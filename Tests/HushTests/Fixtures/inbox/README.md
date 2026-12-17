# Inbox fixtures: HAND-BUILT GUESSES

These JSON files imitate `https://www.instagram.com/api/v1/direct_v2/inbox/`, Instagram's private web API.
We could not fetch a real response, because the sandbox can't reach instagram.com and the API needs a logged-in session.
The field names (`read_state`, `last_seen_at`, `last_permanent_item`, `muted`, `pending`, `item_type` values) are best guesses.
When you can, replace them with a real response: Safari Web Inspector > Network on instagram.com/direct/inbox/.
Strip names, ids and message text before committing it.
