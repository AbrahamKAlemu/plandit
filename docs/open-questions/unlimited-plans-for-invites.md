# Open question: "unlimited plans for inviting friends"

Status: open, December 2, 2026. Raised by: the team. Decision needed from: Abraham and the team.
Not built, and nothing in the app depends on it.

## The idea as raised

Reward people who invite friends with "unlimited plans".

## Why it's a question first, not a task

Plandit has **no plan limit today**: anyone can build as many plans as they like, free. "Unlimited
plans" only means something if we first add a limit, which changes the product for everyone. That's
a product and business decision, not an engineering one.

## Options

1. **Don't add limits; reward invites some other way.** For example a badge, a "planned with N
   friends" stat in Profile, or early access to a feature. Nothing gets worse for anyone.
2. **Free tier with a monthly plan cap, lifted by invites.** For example 5 plans a month, unlimited
   after 1 friend joins through your link. This needs a cap that feels fair, a counter, copy that
   explains it, and App Review care: rewards for invites are allowed, but the app can't make
   features *depend on* sharing in a way App Review treats as spam (guideline 3.2.2 on
   incentivized actions). Persona Grace (lowest budget) and Marcus (no saves) are the ones a cap
   hurts most.
3. **Paid tier later, invites as a trial.** Out of scope for a class project, and adds payments.

## What we'd need to decide

- Is there a limit at all? If yes, what number, and per what period?
- What counts as a successful invite? Friend accepted, or the friend built a plan? (Accepted is
  easy to game with throwaway accounts. "Built a plan" matches the class metrics' "real user".)
- Does it apply to existing users, or only new sign-ups?
- How do we explain it in the app and the App Store listing without sounding like a paywall?

## Engineering notes (for after a decision)

- Invites already exist (`FriendInvite`, `/f/<token>`), and accepting one is recorded as an
  accepted `FriendRequest`, so "friends who joined through my link" can be counted. That needs a
  `via_invite` flag on the request (a small new migration in `plandit.friends`).
- A plan cap would need server-side counting, or it's easy to get around: the snapshot sync is
  last writer wins. That's a change in Abraham's `core`/`plans` code.

## Recommendation

Option 1 for now. It rewards inviting without making Plandit worse for anyone, and it doesn't need
App Review or pricing decisions before the class ends.
