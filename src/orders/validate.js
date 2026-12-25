import { createHash } from 'node:crypto';

export const LIMITS = { maxItems: 50, maxQuantity: 100, maxUnitPriceCents: 1_000_000 };

// Pure functions: no DB, no HTTP. That's what makes them cheap to unit test.

export function isValidIdempotencyKey(key) {
  // 1-255 visible ASCII characters; clients usually send a UUID.
  return typeof key === 'string' && /^[\x21-\x7E]{1,255}$/.test(key);
}

export function validateOrder(body) {
  if (body === null || typeof body !== 'object' || Array.isArray(body)) {
    return { ok: false, errors: ['body must be a JSON object'] };
  }
  const errors = [];
  const { customerId, items } = body;

  if (typeof customerId !== 'string' || customerId.trim() === '' || customerId.length > 64) {
    errors.push('customerId must be a non-empty string of at most 64 characters');
  }
  if (!Array.isArray(items) || items.length === 0 || items.length > LIMITS.maxItems) {
    errors.push(`items must be an array of 1-${LIMITS.maxItems} items`);
  } else {
    items.forEach((item, i) => {
      if (item === null || typeof item !== 'object') {
        errors.push(`items[${i}] must be an object`);
        return;
      }
      if (typeof item.sku !== 'string' || item.sku.trim() === '') {
        errors.push(`items[${i}].sku must be a non-empty string`);
      }
      if (!Number.isInteger(item.quantity) || item.quantity < 1 || item.quantity > LIMITS.maxQuantity) {
        errors.push(`items[${i}].quantity must be an integer from 1 to ${LIMITS.maxQuantity}`);
      }
      if (!Number.isInteger(item.unitPriceCents) || item.unitPriceCents < 0 || item.unitPriceCents > LIMITS.maxUnitPriceCents) {
        errors.push(`items[${i}].unitPriceCents must be an integer from 0 to ${LIMITS.maxUnitPriceCents}`);
      }
    });
  }
  if (errors.length > 0) return { ok: false, errors };

  // Keep only known fields, in a fixed order, so the request hash is stable.
  const cleanItems = items.map(({ sku, quantity, unitPriceCents }) => ({ sku, quantity, unitPriceCents }));
  const totalCents = cleanItems.reduce((sum, it) => sum + it.quantity * it.unitPriceCents, 0);
  return { ok: true, order: { customerId, items: cleanItems, totalCents } };
}

// Fingerprint of the request, stored next to the idempotency key. A retry with the same
// key AND same hash is a replay; same key with a different hash is a client bug (422).
export function requestHash(order) {
  const canonical = JSON.stringify({ customerId: order.customerId, items: order.items });
  return createHash('sha256').update(canonical).digest('hex');
}
