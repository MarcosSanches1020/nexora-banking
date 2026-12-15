// Mirror of the realm passwordPolicy in keycloak/realm/nexora-realm.json:
// length(8) and lowerCase(1) and upperCase(1) and digits(1) and specialChars(1) and notEmail
// The server is the one that rejects; this list only guides the user. Change both together.
export const MIN_LENGTH = 8;
export const MIN_LOWER_CASE = 1;
export const MIN_UPPER_CASE = 1;
export const MIN_DIGITS = 1;
export const MIN_SPECIAL_CHARS = 1;

// Same character classes as Java's Character.isLowerCase/isUpperCase/isDigit/isLetterOrDigit,
// tested per UTF-16 unit like the Keycloak policy providers do.
const LOWER_CASE = /\p{Lowercase}/u;
const UPPER_CASE = /\p{Uppercase}/u;
const DIGIT = /\p{Nd}/u;
const LETTER_OR_DIGIT = /[\p{L}\p{Nd}]/u;

export const PASSWORD_RULES = [
  { id: "length", label: `${MIN_LENGTH} ou mais caracteres`, isMet: ({ password }) => password.length >= MIN_LENGTH },
  { id: "lowerCase", label: "Letra minúscula", isMet: ({ password }) => countUnits(password, isLowerCase) >= MIN_LOWER_CASE },
  { id: "upperCase", label: "Letra maiúscula", isMet: ({ password }) => countUnits(password, isUpperCase) >= MIN_UPPER_CASE },
  { id: "digits", label: "Número", isMet: ({ password }) => countUnits(password, isDigit) >= MIN_DIGITS },
  { id: "specialChars", label: "Caractere especial (ex.: ! @ # $)", isMet: ({ password }) => countUnits(password, isSpecialChar) >= MIN_SPECIAL_CHARS },
  { id: "notEmail", label: "Diferente do seu e-mail", isMet: ({ password, email }) => password.length > 0 && !equalsIgnoreCase(password, email) },
];

export function evaluatePassword(password, email = "") {
  return PASSWORD_RULES.map((rule) => ({ id: rule.id, label: rule.label, met: rule.isMet({ password, email }) }));
}

function isLowerCase(unit) {
  return LOWER_CASE.test(unit);
}

function isUpperCase(unit) {
  return UPPER_CASE.test(unit);
}

function isDigit(unit) {
  return DIGIT.test(unit);
}

function isSpecialChar(unit) {
  return !LETTER_OR_DIGIT.test(unit);
}

function countUnits(text, predicate) {
  return text.split("").filter(predicate).length;
}

// Java String.equalsIgnoreCase: same length, each UTF-16 unit equal after upper- or lower-casing.
function equalsIgnoreCase(left, right) {
  if (left.length !== right.length) {
    return false;
  }
  return left.split("").every((unit, index) => {
    const other = right[index];
    return unit === other || unit.toUpperCase() === other.toUpperCase() || unit.toLowerCase() === other.toLowerCase();
  });
}
