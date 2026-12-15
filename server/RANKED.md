# Ranked play · pre-release

The public service runs casual matches. The Apple client has no production sign-in yet. Without verified identity, daily gifts are unavailable and the ranked page offers free practice. No real tokens have been issued or spent.

## Play and progression

Table I shows the selected map, placement progress or rank, balance and quoted entry amount. Confirm to queue. Practice is local. Once seated, the referee rebuilds the board and accepts only turn inputs from the assigned seat. The server runs the same Zig rules and 120 Hz Jolt physics as the game, sends 20 snapshots per second and scores three rounds. The result uses total silver, with ties sharing a place. Casual and LAN matches never enter these standings.

The following parameters are specific to this game. The design draws on [Glicko](https://www.glicko.net/glicko/glicko.pdf) and [Riot's explanation of MMR and LP](https://support-leagueoflegends.riotgames.com/hc/en-us/articles/4405781372051-MMR-Rank-and-LP).

* Hidden MMR starts at 1500 with uncertainty RD 200. Each valid match is one rating period. A higher total than a rival earns 1, a tie 0.5, a loss 0. Average the two comparisons, with each contributing half the normal Glicko information. Calculate all changes from pre-match ratings. RD cannot fall below 50. Each complete idle day adds 225 to its variance, capped at RD 200. Inactivity alone leaves MMR and LP unchanged.
* Match the oldest compatible trio on one layout, preferring the narrowest spread around the oldest eligible player. Each player's allowable gap starts at 100 MMR, widens by 50 every 15 seconds and stops at 350. Both players in every pair must accept the gap.
* First five valid games update MMR immediately. Game five assigns cumulative LP equal to rounded 1.5 × (MMR − RD/2 − 1100), floored at zero. Each 100 LP advances one division. Bronze, Silver, Gold, Platinum and Diamond each run III, II, I. Crown begins at 1500. Crossing down uses the same thresholds, retaining any remainder.
* Afterwards the change is 48 × (actual − expected) plus a catch-up term, rounded once at the end. The term is (target − LP) / 25 capped at ±10. Target is 1.5 × (pre-game MMR − 1100), floored at zero. A solo first gains 6–40, second moves within ±12, last loses 6–40. Tied first gains 0–24, tied last loses 0–24. LP never goes negative. A three-way tie is recorded with no rating or placement change.
* A disconnect pauses play for up to 60 seconds from the first missing seat. Only the original verified account can reclaim its missing seat in that match and layout. Expired or interrupted games award nothing. The last result can be retrieved while the table is retained. Repeating a match ID with the same result returns the original receipt. Conflicting results fail. A service restart preserves settled standings and receipts. It ends live matches.

## Reproduce in isolation

Run from the project root with the cached game dependencies. The replay uses three hidden Mac clients, independent loopback identities and synthetic values from the Go test binary. Use a fresh capture directory for each run.

```sh
server/referee.sh macosx
scripts/build.sh test
cd server
export SHARDS_REFEREE="$PWD/../build/macosx/shards-referee"
go test -race -count=1 ./...
SHARDS_RANKED_CAPTURE=ranked-local go test -race -count=1 -timeout 5m -run TestMacReplay .
```

## Before deployment

1. Integrate an approved sign-in flow for the Apple client. The service sends the existing bearer session only to the private authority's `/identify` endpoint over a Unix socket. The authority must verify it and return a stable, unique account. User-supplied account labels are ignored.
2. Agree on token nature, origin, precision, reward amount and reset time, entry cost, charging point, cancellation, refunds and settlement. The authority must implement `/view`, atomic `/claim` by account and period, and `/authorize` for the three account-bound offers. The current integration checks admission only. There is no production monetary settlement.
3. Review the Linux bundle and resource limits. Use one writer and a private durable season directory. The process needs `-season-dir` and `-accounts-socket` together. Both are absent by default. Back up and restore-test the directory. The single-writer JSON store rewrites the season on each commit. Reassess size before expanding beyond the pilot.
4. After approval, start an isolated candidate on the private network, verify account binding, cold restart, replay, reconnect and casual compatibility, then drain sessions before switching the game route. Keep the old service available. Check existing services and WebSockets after a switch.
5. If checks fail, close new admissions, drain the candidate and restore the old casual route. Preserve the season and any external ledger for reconciliation. Never restore an old ledger over newer transactions.
