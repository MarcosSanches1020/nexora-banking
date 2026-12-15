import { test } from "node:test";
import assert from "node:assert/strict";
import { evaluatePassword, PASSWORD_RULES } from "../themes/nexora/login/resources/js/password-rules.js";

const EMAIL = "ana@nexora.dev";
const STRONG_PASSWORD = "Nexora#2026";

function isRuleMet(ruleId, password, email = EMAIL) {
  return evaluatePassword(password, email).find((result) => result.id === ruleId).met;
}

test("checklist has exactly the six rules of the realm policy, in order", () => {
  assert.deepEqual(
    PASSWORD_RULES.map((rule) => rule.id),
    ["length", "lowerCase", "upperCase", "digits", "specialChars", "notEmail"],
  );
});

test("strong password meets every rule", () => {
  assert.ok(evaluatePassword(STRONG_PASSWORD, EMAIL).every((result) => result.met));
});

test("empty password meets no rule", () => {
  assert.ok(evaluatePassword("", EMAIL).every((result) => !result.met));
});

test("length needs at least 8 characters", () => {
  assert.equal(isRuleMet("length", "Nex#202"), false);
  assert.equal(isRuleMet("length", "Nex#2026"), true);
});

test("lowerCase needs a lowercase letter, accented ones included", () => {
  assert.equal(isRuleMet("lowerCase", "NEXORA#2026"), false);
  assert.equal(isRuleMet("lowerCase", "NEXORa#2026"), true);
  assert.equal(isRuleMet("lowerCase", "NEXORç#2026"), true);
});

test("upperCase needs an uppercase letter, accented ones included", () => {
  assert.equal(isRuleMet("upperCase", "nexora#2026"), false);
  assert.equal(isRuleMet("upperCase", "Nexora#2026"), true);
  assert.equal(isRuleMet("upperCase", "Ébano#2026"), true);
});

test("digits needs a digit", () => {
  assert.equal(isRuleMet("digits", "Nexora#Bank"), false);
  assert.equal(isRuleMet("digits", "Nexora#Bank1"), true);
});

test("specialChars counts anything that is neither letter nor digit, space included", () => {
  assert.equal(isRuleMet("specialChars", "Nexora2026"), false);
  assert.equal(isRuleMet("specialChars", "Nexora_2026"), true);
  assert.equal(isRuleMet("specialChars", "Nexora 2026"), true);
});

test("specialChars does not count accented letters", () => {
  assert.equal(isRuleMet("specialChars", "Açaí2026"), false);
});

test("notEmail fails when the password is the email, ignoring case", () => {
  assert.equal(isRuleMet("notEmail", EMAIL), false);
  assert.equal(isRuleMet("notEmail", "Ana@Nexora.DEV"), false);
  assert.equal(isRuleMet("notEmail", STRONG_PASSWORD), true);
});

test("notEmail is met while the email is still blank, like the server with no email", () => {
  assert.equal(isRuleMet("notEmail", STRONG_PASSWORD, ""), true);
});
