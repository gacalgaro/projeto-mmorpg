const API_BASE = (window.MMORPG_API_BASE || "http://localhost:8080").replace(/\/+$/, "");
const TOKEN_KEY = "mmorpg_jwt_token";
const EMAIL_KEY = "mmorpg_account_email";

const statusEl = document.getElementById("server-status");
const realmsGrid = document.getElementById("realms-grid");
const realmSelect = document.getElementById("char-realm");

const authView = document.getElementById("auth-view");
const dashboardView = document.getElementById("dashboard-view");
const loginForm = document.getElementById("login-form");
const registerForm = document.getElementById("register-form");
const authFeedback = document.getElementById("auth-feedback");

const accountEmailDisplay = document.getElementById("account-email-display");
const logoutBtn = document.getElementById("logout-btn");
const createCharForm = document.getElementById("create-char-form");
const charFeedback = document.getElementById("char-feedback");
const charactersList = document.getElementById("characters-list");
const refreshCharsBtn = document.getElementById("refresh-chars-btn");

function setFeedback(el, message, type = "") {
  el.textContent = message;
  el.className = type ? `feedback ${type}` : "feedback";
}

function getToken() {
  return localStorage.getItem(TOKEN_KEY) || "";
}

function saveSession(token, email) {
  localStorage.setItem(TOKEN_KEY, token);
  localStorage.setItem(EMAIL_KEY, email);
}

function clearSession() {
  localStorage.removeItem(TOKEN_KEY);
  localStorage.removeItem(EMAIL_KEY);
}

async function apiRequest(path, options = {}) {
  const headers = { "Content-Type": "application/json", ...(options.headers || {}) };
  const token = getToken();
  if (token) {
    headers["Authorization"] = `Bearer ${token}`;
  }

  const res = await fetch(`${API_BASE}${path}`, { ...options, headers });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const err = new Error(data.error || `Erro HTTP ${res.status}`);
    err.status = res.status;
    throw err;
  }
  return data;
}

async function checkServerHealth() {
  try {
    await apiRequest("/health");
    statusEl.textContent = "Servidor Online • Base de Dados Ligada";
    statusEl.className = "status-pill status-online";
  } catch {
    statusEl.textContent = "Servidor Offline (verifique go run em :8080)";
    statusEl.className = "status-pill status-offline";
  }
}

function createBadge(text, styleClass) {
  const span = document.createElement("span");
  span.className = `badge ${styleClass}`;
  span.textContent = text;
  return span;
}

async function loadRealms() {
  try {
    const realms = await apiRequest("/api/realms");
    realmsGrid.innerHTML = "";
    realmSelect.innerHTML = "";

    realms.forEach((realm) => {
      const card = document.createElement("article");
      card.className = "card realm-card";

      const modeBadge = createBadge(
        realm.permadeath ? "Hardcore" : "PvP Aberto",
        realm.permadeath ? "badge-danger" : "badge-gold"
      );

      const title = document.createElement("h3");
      title.textContent = realm.name;

      const desc = document.createElement("p");
      desc.textContent = realm.description;

      const tags = document.createElement("div");
      tags.className = "tags";
      tags.appendChild(
        createBadge(realm.pvp_enabled ? "PvP Livre" : "Sem PvP Aberto", realm.pvp_enabled ? "badge-danger" : "badge-success")
      );
      tags.appendChild(
        createBadge(realm.permadeath ? "Morte Permanente" : "Drop + Perda de XP", realm.permadeath ? "badge-danger" : "badge-gold")
      );
      if (realm.duel_enabled) {
        tags.appendChild(createBadge("Duelo Seguro 1v1", "badge-blue"));
      }

      card.append(modeBadge, title, desc, tags);
      realmsGrid.appendChild(card);

      const opt = document.createElement("option");
      opt.value = realm.code;
      opt.textContent = realm.name;
      realmSelect.appendChild(opt);
    });
  } catch (err) {
    realmsGrid.innerHTML = "";
    const msg = document.createElement("div");
    msg.className = "card";
    msg.textContent = `Não foi possível carregar os servidores: ${err.message}`;
    realmsGrid.appendChild(msg);
  }
}

async function loadCharacters() {
  charactersList.innerHTML = '<p class="muted">A carregar personagens...</p>';
  try {
    const chars = await apiRequest("/api/characters");
    charactersList.innerHTML = "";

    if (chars.length === 0) {
      const empty = document.createElement("p");
      empty.className = "muted";
      empty.textContent = "Ainda não tem personagens. Crie o primeiro no formulário ao lado.";
      charactersList.appendChild(empty);
      return;
    }

    chars.forEach((c) => {
      const item = document.createElement("div");
      item.className = "char-item";

      const top = document.createElement("div");
      top.className = "char-top";

      const nameEl = document.createElement("span");
      nameEl.className = "char-name";
      nameEl.textContent = `${c.name} (Nv. ${c.level})`;

      const badges = document.createElement("div");
      badges.className = "tags";
      badges.appendChild(
        createBadge(c.realm_name, c.realm_code === "survival" ? "badge-danger" : "badge-gold")
      );
      badges.appendChild(
        createBadge(c.is_alive ? "Vivo" : "Caído", c.is_alive ? "badge-success" : "badge-danger")
      );

      top.append(nameEl, badges);

      const stats = document.createElement("div");
      stats.className = "char-stats";
      const statEntries = [
        `HP: ${c.hp}/${c.max_hp}`,
        `MP: ${c.mp}/${c.max_mp}`,
        `Ouro: ${c.gold} GP`,
        `Mapa: ${c.map_id} (${c.pos_x}, ${c.pos_y})`,
        `Espada XP: ${c.skill_sword_xp}`,
        `Magia XP: ${c.skill_magic_xp}`,
      ];
      statEntries.forEach((text) => {
        const s = document.createElement("span");
        s.textContent = text;
        stats.appendChild(s);
      });

      item.append(top, stats);
      charactersList.appendChild(item);
    });
  } catch (err) {
    if (err.status === 401) {
      clearSession();
      renderSessionState();
      setFeedback(authFeedback, "A sua sessão expirou. Inicie sessão novamente.", "error");
      return;
    }
    charactersList.innerHTML = "";
    const p = document.createElement("p");
    p.className = "feedback error";
    p.textContent = `Erro ao carregar personagens: ${err.message}`;
    charactersList.appendChild(p);
  }
}

function renderSessionState() {
  const token = getToken();
  const email = localStorage.getItem(EMAIL_KEY) || "";
  if (token) {
    authView.classList.add("hidden");
    dashboardView.classList.remove("hidden");
    accountEmailDisplay.textContent = email;
    loadCharacters();
  } else {
    dashboardView.classList.add("hidden");
    authView.classList.remove("hidden");
  }
}

document.querySelectorAll(".tab").forEach((btn) => {
  btn.addEventListener("click", () => {
    document.querySelectorAll(".tab").forEach((b) => b.classList.remove("active"));
    btn.classList.add("active");
    const tab = btn.dataset.tab;
    loginForm.classList.toggle("hidden", tab !== "login");
    registerForm.classList.toggle("hidden", tab !== "register");
    setFeedback(authFeedback, "");
  });
});

loginForm.addEventListener("submit", async (e) => {
  e.preventDefault();
  setFeedback(authFeedback, "A autenticar...");
  const email = document.getElementById("login-email").value.trim();
  const password = document.getElementById("login-password").value;

  try {
    const data = await apiRequest("/api/login", {
      method: "POST",
      body: JSON.stringify({ email, password }),
    });
    saveSession(data.token, data.email);
    loginForm.reset();
    setFeedback(authFeedback, "");
    renderSessionState();
  } catch (err) {
    setFeedback(authFeedback, err.message, "error");
  }
});

registerForm.addEventListener("submit", async (e) => {
  e.preventDefault();
  setFeedback(authFeedback, "A criar conta...");
  const email = document.getElementById("register-email").value.trim();
  const password = document.getElementById("register-password").value;

  try {
    await apiRequest("/api/register", {
      method: "POST",
      body: JSON.stringify({ email, password }),
    });
    const loginData = await apiRequest("/api/login", {
      method: "POST",
      body: JSON.stringify({ email, password }),
    });
    saveSession(loginData.token, loginData.email);
    registerForm.reset();
    setFeedback(authFeedback, "");
    renderSessionState();
  } catch (err) {
    setFeedback(authFeedback, err.message, "error");
  }
});

createCharForm.addEventListener("submit", async (e) => {
  e.preventDefault();
  setFeedback(charFeedback, "A criar personagem...");
  const name = document.getElementById("char-name").value.trim();
  const realm_code = realmSelect.value;

  try {
    const created = await apiRequest("/api/characters", {
      method: "POST",
      body: JSON.stringify({ name, realm_code }),
    });
    createCharForm.reset();
    setFeedback(charFeedback, `Personagem "${created.name}" criado em ${created.realm_name}!`, "success");
    await loadCharacters();
  } catch (err) {
    setFeedback(charFeedback, err.message, "error");
  }
});

logoutBtn.addEventListener("click", () => {
  clearSession();
  renderSessionState();
});

refreshCharsBtn.addEventListener("click", loadCharacters);

checkServerHealth();
loadRealms();
renderSessionState();
