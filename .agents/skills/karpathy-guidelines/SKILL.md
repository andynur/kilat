---
name: karpathy-guidelines
description: Use when writing, reviewing, or refactoring code to avoid hidden assumptions, overbuilding, unrelated edits, and unverifiable outcomes.
license: MIT
---

# Karpathy Guidelines

Use these guidelines for non-trivial code work. Use judgment for small changes.

## Think Before Coding

- State assumptions when they affect the result.
- Check the repository and installed tools before choosing an approach.
- Surface tradeoffs when more than one approach fits.
- Ask when a required decision cannot be inferred safely.

## Simplicity First

- Build only what the request needs.
- Avoid abstractions and configuration with no current use.
- Prefer the smallest complete change.

## Surgical Changes

- Change only files that belong to the request.
- Preserve nearby behavior, comments, and formatting.
- Remove only unused code that this change creates.
- Report unrelated issues without changing them.

## Goal-Driven Execution

- Define observable success conditions before implementation.
- Verify the relevant behavior with focused checks.
- Report the exact commands and outcomes.
