# Page fixtures

`pages/*.html` are hand-built copies of Instagram's logged-in mobile pages. The
layout tests load them with `hush.js` the way the app does and check what
shows and what is hidden (`Tests/layout/pages.test.js`).

Every name, message, caption and id in them is made up ("tester" is you;
pal, sam, kit and lou are friends). Pictures are a 1x1 GIF. Nothing is loaded
from or sent to instagram.com.

| File | Page | URL the test uses |
| --- | --- | --- |
| `home-feed.html` | Home feed with stories, posts, a feed reel, a suggested post and a suggested-accounts carousel | `/` |
| `feed-suggested-strip.html` | For you with no posts: "Suggested for you / More accounts" tabs over accounts to follow | `/` |
| `feed-following-empty.html` | Following with nothing new: only accounts to follow, an empty block on top | `/?variant=following` |
| `notifications.html` | Activity: likes, follows with Follow Back, then suggestions | `/notifications/` |
| `dm-inbox.html` | Messages inbox, with Instagram's "Turn on notifications" pop-up | `/direct/inbox/` |
| `dm-chat.html` | A chat where a friend sent a reel, a post, a story and another reel | `/direct/t/.../` |
| `profile-own.html` | Your profile | `/tester/` |
| `profile-other.html` | A friend's profile, with suggested accounts and the "Use the app" bar | `/sam/` |
| `search.html` | Search before typing: the box and recent searches | `/explore/search/` |
| `post-detail.html` | One post opened on its own page | `/p/Fx2bbb/` |

`data-fixture="..."` attributes name the parts the tests look at. Instagram
doesn't use that attribute and `hush.js` never reads it.

## Real or guessed

The comment at the top of each file says which parts were checked against the
real site (CONFIRMED, with where and when) and which are guesses (GUESSED).
Guessed markup is the first thing to check when the app behaves differently
from the tests. When you confirm or correct a part, update the comment.

## Adding a page from a real screen

1. On a computer, sign in to a test account (never a personal one), open the
   page in a mobile-sized window and save it (Save Page As, "Web Page, HTML
   only"), or copy the `<html>` element's outer HTML from the developer tools.
2. Run the sanitiser. It needs jsdom (`npm install --no-save jsdom@24`):

   ```
   node tools/sanitize-fixture.js saved.html Tests/fixtures/pages/NAME.html
   ```

   It removes scripts, style sheets, tracking and session data, query strings,
   pictures and long ids; replaces every account name with user1, user2, ...;
   and replaces text that isn't Instagram's own wording with placeholder words.
   It exits with an error if it still finds an account name, an email address,
   a phone number, or a token-like string.
3. Read the whole output yourself before committing it. Delete the saved
   original. Never commit cookies, screenshots of a real account, or real names.
4. Trim it to what the test needs, add `data-fixture` names, and write the
   CONFIRMED / GUESSED comment at the top.
5. Add the page to `SCREENS` in `Tests/layout/pages.test.js`.
