---
paths:
  - "Tests/BenchmarkTests/**"
---

# Benchmarks

What `./build.sh bench` measures, and every budget it holds.

Related: [drawing](drawing.md), [queries](queries.md), [find](find.md), [jump to](jump-to.md), [neighbors](neighbors.md), [build](build.md), [testing](testing.md) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/benchmarks.md](../../docs/topics/benchmarks.md), 71k characters. Search it for the names you're changing (`grep -n TEST_FILTER docs/topics/benchmarks.md`); don't read it whole.

## Don't break

- `./build.sh bench` holds the budgets; `./test.sh` runs the benchmarks small, in debug, without them.
- A time budget is the test thread's CPU time (`Budget`), never the wall clock.
- Run one alone with `TEST_FILTER="Relationship benchmarks" ./build.sh bench`; `BENCH_SIZES=10000,100000` reports 100,000 shapes and holds no budget.
- Each budget is a `Budget` constant (`Budget.cardFrame`, `Budget.fieldKeystroke`) with what it holds said on it.
- The commit hearing a drag of thousands makes no set of their ids (`TypeIndex` goes over the added and the changed shapes in two passes).

## Sections

[Benchmarks](../../docs/topics/benchmarks.md#benchmarks)
