# NOTES — what I'd say in the interview

Write in your own words, one section per day. Each lab gets three lines: what I did, what surprised me, and the matching piece of my project.

## Day 1 — Setup and Docker basics
- Image vs container:
- Layers and caching:
- Volumes (and why the data survived `docker rm`):
- Networks and ports:
- Surprised me:

## Day 2 — The app and its tests
- Liveness vs readiness (and why liveness must not check the DB):
- How my idempotency works (and why the UNIQUE constraint beats an app-level "check then insert"):
- What happens on SIGTERM, step by step:
- Unit vs integration tests, and what each one caught:
- Surprised me:
