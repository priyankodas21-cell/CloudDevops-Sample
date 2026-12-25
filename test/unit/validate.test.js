import { describe, it, expect } from 'vitest';
import { isValidIdempotencyKey, validateOrder, requestHash, LIMITS } from '../../src/orders/validate.js';

const validBody = () => ({
  customerId: 'cust-1',
  items: [
    { sku: 'SKU-1', quantity: 2, unitPriceCents: 1250 },
    { sku: 'SKU-2', quantity: 1, unitPriceCents: 500 },
  ],
});

describe('isValidIdempotencyKey', () => {
  it('accepts a UUID', () => {
    expect(isValidIdempotencyKey('3f1c6c1e-6a3b-4c0e-9a51-2a2f5f0f8b11')).toBe(true);
  });
  it.each([undefined, '', ' ', 'has space', 'x'.repeat(256), 'tab\there'])('rejects %j', (key) => {
    expect(isValidIdempotencyKey(key)).toBe(false);
  });
});

describe('validateOrder', () => {
  it('accepts a valid order and computes the total server-side', () => {
    const result = validateOrder(validBody());
    expect(result.ok).toBe(true);
    expect(result.order.totalCents).toBe(2 * 1250 + 500);
  });

  it('ignores a client-supplied total and unknown fields', () => {
    const body = { ...validBody(), totalCents: 1, admin: true };
    body.items[0].discount = 99;
    const result = validateOrder(body);
    expect(result.order.totalCents).toBe(3000);
    expect(result.order).not.toHaveProperty('admin');
    expect(result.order.items[0]).not.toHaveProperty('discount');
  });

  it.each([null, [], 'text', 42])('rejects a non-object body: %j', (body) => {
    expect(validateOrder(body).ok).toBe(false);
  });

  it('reports every problem, not just the first', () => {
    const result = validateOrder({ customerId: '', items: [{ sku: '', quantity: 0, unitPriceCents: -1 }] });
    expect(result.ok).toBe(false);
    expect(result.errors).toHaveLength(4);
  });

  it('rejects empty and oversized item lists', () => {
    expect(validateOrder({ customerId: 'c', items: [] }).ok).toBe(false);
    const tooMany = Array.from({ length: LIMITS.maxItems + 1 }, () => ({ sku: 'S', quantity: 1, unitPriceCents: 1 }));
    expect(validateOrder({ customerId: 'c', items: tooMany }).ok).toBe(false);
  });

  it('rejects non-integer quantities and prices', () => {
    expect(validateOrder({ customerId: 'c', items: [{ sku: 'S', quantity: 1.5, unitPriceCents: 1 }] }).ok).toBe(false);
    expect(validateOrder({ customerId: 'c', items: [{ sku: 'S', quantity: 1, unitPriceCents: '100' }] }).ok).toBe(false);
  });
});

describe('requestHash', () => {
  it('is stable regardless of key order or extra fields in the request', () => {
    const a = validateOrder(validBody()).order;
    const reordered = {
      items: validBody().items.map(({ unitPriceCents, quantity, sku }) => ({ unitPriceCents, quantity, sku })),
      customerId: 'cust-1',
      note: 'ignored',
    };
    const b = validateOrder(reordered).order;
    expect(requestHash(a)).toBe(requestHash(b));
  });

  it('changes when the order changes', () => {
    const a = validateOrder(validBody()).order;
    const changed = validBody();
    changed.items[0].quantity = 3;
    expect(requestHash(a)).not.toBe(requestHash(validateOrder(changed).order));
  });
});
