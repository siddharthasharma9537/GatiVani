// Speech-only normalization for unambiguous Indian currency amounts.
const SMALL = [
  "సున్నా", "ఒకటి", "రెండు", "మూడు", "నాలుగు", "ఐదు", "ఆరు", "ఏడు", "ఎనిమిది", "తొమ్మిది",
  "పది", "పదకొండు", "పన్నెండు", "పదమూడు", "పద్నాలుగు", "పదిహేను", "పదహారు",
  "పదిహేడు", "పద్దెనిమిది", "పంతొమ్మిది",
];
const TENS = ["", "", "ఇరవై", "ముప్పై", "నలభై", "యాభై", "అరవై", "డెబ్బై", "ఎనభై", "తొంభై"];

function cardinal(n: number): string {
  if (n < SMALL.length) return SMALL[n];
  if (n < 100) return TENS[Math.floor(n / 10)] + (n % 10 ? " " + SMALL[n % 10] : "");
  if (n < 1000) {
    const hundreds = Math.floor(n / 100);
    const rest = n % 100;
    if (hundreds === 1) return rest ? "నూట " + cardinal(rest) : "వంద";
    return cardinal(hundreds) + (rest ? " వందల " + cardinal(rest) : " వందలు");
  }
  for (const [unit, one, plural, link] of [
    [10000000, "కోటి", "కోట్లు", "కోట్ల"],
    [100000, "లక్ష", "లక్షలు", "లక్షల"],
    [1000, "వెయ్యి", "వేలు", "వేల"],
  ] as const) {
    if (n < unit) continue;
    const count = Math.floor(n / unit);
    const rest = n % unit;
    const head = count === 1 ? one : cardinal(count) + " " + (rest ? link : plural);
    return head + (rest ? " " + cardinal(rest) : "");
  }
  return "";
}

const TERMINAL_FORMS: Record<string, string> = {
  " వందలు": " వందల", " వేలు": " వేల", " లక్షలు": " లక్షల", " కోట్లు": " కోట్ల",
};

const DIGITS = /[౦-౯]/g;
const toAscii = (s: string) => s.replace(DIGITS, (d) => String(d.charCodeAt(0) - 0x0c66));
const GROUPED = /^(?:\d+|\d{1,2}(?:,\d{2})*,\d{3}|\d{1,3}(?:,\d{3})+)$/;
// No newlines between the marker and amount, and no partial prices, words, or ranges.
// Currency labels already written out in Telugu are left as they are.
const INR = /(?:₹|(?<![\p{L}\p{N}])Rs\.?)[ \t\u00a0\u202f]*([+\-−]?[0-9౦-౯]+(?:,[0-9౦-౯]+)*)(?:\.([0-9౦-౯]{1,2}))?(కే|కు|కి|తో|లో|ను|ని|గా)?(?![\p{L}\p{N}]|[.,][\p{N}]|[ \t]*[-–—][ \t]*[0-9౦-౯])/giu;

export function normalizeTeluguCurrency(text: string): string {
  return text.replace(INR, (match, rawWhole: string, rawFraction: string | undefined, suffix: string | undefined, offset: number) => {
    const before = text.slice(Math.max(0, offset - 1), offset);
    // A leading sign outside the marker would otherwise become detached from the amount.
    if (/[+\-−–—]/.test(before)) return match;
    const after = text.slice(offset + match.length, offset + match.length + 45);
    // Do not expand just the number when the source includes a scale or unit.
    if (/^[ \t\u00a0\u202f]+(?:లక్ష|కోటి|కోట్ల|కోట్లు|వేలు|వేల|వంద|రూపాయ|lakh|lac\b|crore|million|billion|thousand|rupees|paise)/iu.test(after)) return match;
    if (/^[ \t]*[-–—][ \t]*(?:₹|Rs\.?)/iu.test(after)) return match;
    const whole = toAscii(rawWhole);
    const digits = whole.replace(/^[+\-−]/, "");
    if (!GROUPED.test(digits)) return match;
    const rupees = Number(digits.replaceAll(",", ""));
    if (!Number.isSafeInteger(rupees) || rupees > 999999999) return match;
    const paise = Number(toAscii(rawFraction ?? "").padEnd(2, "0"));
    const amount = rupees === 1 ? "ఒక రూపాయి" : cardinal(rupees).replace(/ (వందలు|వేలు|లక్షలు|కోట్లు)$/, (tail) => TERMINAL_FORMS[tail] ?? tail) + " రూపాయలు";
    const sign = /^[\-−]/.test(whole) ? "మైనస్ " : whole.startsWith("+") ? "ప్లస్ " : "";
    const inflect = (phrase: string) => {
      if (!suffix) return phrase;
      if (/లు$/.test(phrase)) return phrase.replace(/లు$/, suffix === "గా" ? "లుగా" : "ల" + suffix);
      if (/రూపాయి$/.test(phrase) && suffix === "కు") return phrase + "కి";
      return phrase + suffix;
    };
    const fraction = paise === 1 ? "ఒక పైసా" : cardinal(paise) + " పైసలు";
    return sign + (paise ? amount + " " + inflect(fraction) : inflect(amount));
  });
}
