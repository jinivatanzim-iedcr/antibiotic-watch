// The phone's preview formulas must give the same answers as the database (tests/sql/test_all.sql).
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { redLine, wilson, weekStatus, weekOf, lastEndedWeek, weekLabel, bnDigits, pct, randomPositions, isFirstSaturdayOfMonth } from '../src/engine/calc.js'
const r3 = (v) => Math.round(v * 1000) / 1000
test('red line matches the proposal', () => {
  assert.equal(r3(redLine(5 / 30, 10)), 0.398)
  assert.equal(r3(redLine(5 / 30, 30)), 0.3)
  assert.equal(Math.round(redLine(0.15, 20) * 100), 31)
  assert.equal(Math.round(redLine(5 / 30, 18) * 100), 34)
  assert.equal(redLine(null, 10), null)
})
test('Wilson interval 12 of 30 is 25% to 58%', () => {
  const [lo, hi] = wilson(12, 30)
  assert.equal(Math.round(lo * 100), 25); assert.equal(Math.round(hi * 100), 58)
})
test('one week above is orange, two in a row is red', () => {
  const p = 5 / 30
  assert.equal(weekStatus({ x: 11, n: 30, p, week: '2026-12-05', prev: { above: false } }).status, 'above')
  assert.equal(weekStatus({ x: 12, n: 30, p, week: '2026-12-12', prev: { above: true, run_above: 1 } }).status, 'red')
  assert.equal(weekStatus({ x: 9, n: 30, p, week: '2026-12-12', prev: { above: true, run_above: 1 } }).status, 'within')   // 30.0% is not above 30.003%
  assert.equal(weekStatus({ x: 5, n: 30, p, week: '2026-10-10', baselineLastWeek: '2026-10-17' }).status, 'baseline')
})
test('weeks run Saturday to Thursday', () => {
  assert.equal(weekOf('2026-12-23'), '2026-12-19')
  assert.equal(lastEndedWeek('2026-12-23'), '2026-12-12')
  assert.equal(lastEndedWeek('2026-12-25'), '2026-12-19')
  assert.equal(isFirstSaturdayOfMonth('2027-01-02'), true)
})
test('labels in Bangla', () => {
  assert.equal(weekLabel('2026-12-12', 'bn'), '১২–১৭ ডিসেম্বর')
  assert.equal(weekLabel('2026-12-12', 'en'), '12–17 Dec')
  assert.equal(bnDigits(pct(0.4)), '৪০%')
})
test('random picks are distinct and in range', () => {
  for (let i = 0; i < 200; i++) {
    const p = randomPositions(6, 30)
    assert.equal(new Set(p).size, 6); assert.ok(p.every((v) => v >= 1 && v <= 30))
  }
})
