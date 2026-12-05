import assert from "node:assert/strict";
import { test } from "node:test";
import { normalizeTeluguCurrency as normalize } from "./spoken_currency.ts";

test("reads currency automatically without changing bare numbers or years", () => {
  assert.equal(
    normalize("2026లో 12 బస్సులు. ఒక్కో టికెట్ ధర ₹150. QR కోడ్."),
    "2026లో 12 బస్సులు. ఒక్కో టికెట్ ధర నూట యాభై రూపాయలు. QR కోడ్.",
  );
  assert.equal(normalize("₹1, ₹0, ₹ ౧౫౦"), "ఒక రూపాయి, సున్నా రూపాయలు, నూట యాభై రూపాయలు");
});
test("reads grouped rupee amounts and actual paise", () => {
  assert.equal(normalize("₹1,50,000; Rs. 150.50; ₹1.01"),
    "లక్ష యాభై వేల రూపాయలు; నూట యాభై రూపాయలు యాభై పైసలు; ఒక రూపాయి ఒక పైసా");
  assert.equal(normalize("₹2,00,001; ₹5.00"), "రెండు లక్షల ఒకటి రూపాయలు; ఐదు రూపాయలు");
});
test("leaves malformed, incomplete, and ambiguous amounts unchanged", () => {
  for (const input of [
    "₹", "₹1,2,3", "₹150.555", "₹150–200", "₹150–₹200", "₹150abc", "₹\n150", "-₹150", "$150",
    "నూట యాభై రూపాయలు", "qrRs150", "₹1,000,000,000", "₹150 కోట్లు", "₹50 lakh", "₹150 రూపాయలు",
  ]) assert.equal(normalize(input), input);
  const spoken = normalize("టికెట్ ₹150.");
  assert.equal(normalize(spoken), spoken);
});

test("handles adjacent Telugu suffixes found in newspaper copy", () => {
  assert.equal(normalize("రుసుము ₹150గా నిర్ణయించారు. ₹1,250కు కిట్లు."),
    "రుసుము నూట యాభై రూపాయలుగా నిర్ణయించారు. వెయ్యి రెండు వందల యాభై రూపాయలకు కిట్లు.");
  assert.equal(normalize("₹1కు ₹25.50తో ₹50కుX"),
    "ఒక రూపాయికి ఇరవై ఐదు రూపాయలు యాభై పైసలతో ₹50కుX");
});
