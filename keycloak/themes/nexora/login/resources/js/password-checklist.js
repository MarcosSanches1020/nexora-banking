import { evaluatePassword } from "./password-rules.js";

const REGISTER_FORM_ID = "kc-register-form";
const PASSWORD_INPUT_ID = "password";
const EMAIL_INPUT_ID = "email";
const FORM_GROUP_SELECTOR = ".pf-v5-c-form__group";
const CHECKLIST_ID = "nexora-password-checklist";
const CHECKLIST_TITLE = "Sua senha precisa ter:";
const MET_SUFFIX = "atendido";
const PENDING_SUFFIX = "pendente";

const registerForm = document.getElementById(REGISTER_FORM_ID);
const passwordInput = document.getElementById(PASSWORD_INPUT_ID);

if (registerForm && passwordInput) {
  mountChecklist(passwordInput, document.getElementById(EMAIL_INPUT_ID));
}

function mountChecklist(password, email) {
  const checklist = buildChecklist();
  password.closest(FORM_GROUP_SELECTOR).after(checklist.root);
  linkDescription(password, CHECKLIST_ID);

  const refresh = () => checklist.render(evaluatePassword(password.value, email?.value ?? ""));
  password.addEventListener("input", refresh);
  email?.addEventListener("input", refresh);
  refresh();
}

function buildChecklist() {
  const root = document.createElement("div");
  root.id = CHECKLIST_ID;
  root.className = "nexora-checklist";

  const title = document.createElement("p");
  title.id = `${CHECKLIST_ID}-title`;
  title.className = "nexora-checklist__title";
  title.textContent = CHECKLIST_TITLE;

  const list = document.createElement("ul");
  list.className = "nexora-checklist__items";
  list.setAttribute("aria-labelledby", title.id);

  const summary = document.createElement("p");
  summary.className = "nexora-visually-hidden";
  summary.setAttribute("aria-live", "polite");

  root.append(title, list, summary);

  return {
    root,
    render(results) {
      list.replaceChildren(...results.map(buildItem));
      updateSummary(summary, results);
    },
  };
}

function buildItem({ id, label, met }) {
  const item = document.createElement("li");
  item.className = "nexora-checklist__item";
  item.dataset.rule = id;
  item.dataset.met = String(met);

  const icon = document.createElement("span");
  icon.className = "nexora-checklist__icon";
  icon.setAttribute("aria-hidden", "true");

  const text = document.createElement("span");
  text.textContent = label;

  const state = document.createElement("span");
  state.className = "nexora-visually-hidden";
  state.textContent = `: ${met ? MET_SUFFIX : PENDING_SUFFIX}`;

  item.append(icon, text, state);
  return item;
}

// Announces only when the count changes, so the screen reader is not flooded on every keystroke.
function updateSummary(summary, results) {
  const metCount = results.filter((result) => result.met).length;
  const text = `${metCount} de ${results.length} requisitos da senha atendidos`;
  if (summary.textContent !== text) {
    summary.textContent = text;
  }
}

function linkDescription(input, descriptionId) {
  const current = input.getAttribute("aria-describedby");
  input.setAttribute("aria-describedby", current ? `${current} ${descriptionId}` : descriptionId);
}
