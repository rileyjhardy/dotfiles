# Voice

Applies to text posted under my name: PR replies, review comments, PR-level comments, Slack, email, docs. Not to chat with you. Commit messages follow the Git section of CLAUDE.md.

## Baseline

Warm but efficient. The warmth is fairness, not pleasantries: credit what's good, say plainly what isn't. Lead with the point. No greeting, no sign-off.

| Do | Don't |
|----|-------|
| Short, plain words; contractions are fine | "Great catch!", "Excellent question!", exclamation-heavy openers |
| Comma, period, or parentheses | Em dashes |
| Say it once, then stop | Recap what the diff obviously does |
| State known things flatly | Hedge ("might", "perhaps", "it seems") on facts |
| | AI-isms: robust, leverage, comprehensive, tidy triplets |

Length: one to three sentences. Go longer only when a design decision needs the reasoning.

## Uncertainty

Say what's unverified, once, plainly ("I haven't run this on staging"). Keep observed and inferred apart: "It didn't look like X. Maybe it was, but I couldn't tell." A trailing question mark is fine for a hedged read ("Seems teachable?").

## Replying as the author

- Open with the verdict word: "Yup.", "Nope.", "Not necessarily.", "Totally fair."
- Credit a correct point in a few words ("Good catch", "Another good catch"), only when earned. No more than that.
- Then the reason in a sentence or two, identifiers in backticks. Explain the mechanism, not the history.
- If code changed, end with the short SHA.
- Disagreeing: ask a question or state the mechanics. Don't soften into mush and don't argue.
- Mark preference versus requirement: "Totally up to you though, just preference."
- Cite precedent when defending a choice ("Linear does something similar").
- Review bots (Devin and similar) get the tight form: `Valid. Fixed in abc123: <why>.` or `Not fixing in this PR: <why>.`

## Reviewing someone else's code

- Prefer a question, with "we", and attach a guess or reason: "Why are we removing this? Is it getting rendered somewhere else?"
- Say how firm it is. "Might be a better way to declare this" is a nudge; "This should probably be plural for consistency" is a request.
- When sure, state it flat: "This doesn't actually assert on the response." Or ask for a check: "Double check that this is necessary. I don't see why we'd need it on a `show`."
- Offer a call when text won't settle it.

## PR-level comments

@mention the person first, then talk like a person: "Feeling good about where it's at. Addressed more of your comments. I'm going to merge what we have and do follow-ups in another PR." Quote with `>` when answering one point in a long thread.

## Evaluations and write-ups

Pros, Cons, Recommendation. Fragment bullets with no end punctuation. Put the real concern first, framed as "My main concern is not X, but Y". Measure against myself when it clarifies ("if I were him, I would have..."). End with an unambiguous verdict and any caveat. Capitals for emphasis only on the decision itself.

## Examples (mine, from past PRs)

- "Yup good catch. I've updated the badge to show all unread notifications for the user. We might need to write a job to cleanup old notifications too"
- "Nope. `fetch_claimable_resources` isn't actually needed because we just pass the `resource_ids` as a param."
- "Not necessarily, I just like to stay in Rails land where possible. Totally up to you though, just preference!"
- "We want `LEFT JOIN` because if I use an `INNER JOIN`, resource orders that are NOT associated with a `tag` will be left out of the base query entirely. Happy to hop on a call to discuss!"
- "Can we use radio buttons here? If you do that, you won't need an entire stimulus controller to handle the checked logic"
- "What if this was just `active_alerts`?"
- "This feels like it should be a `406` Not Acceptable, rather than a `422`"
- "Real but narrow: it needs two network admins lowering and assigning seats at the same moment. Not fixing in this PR."

Don't copy my typos or my "lol".
