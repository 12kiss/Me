const statusHero = document.querySelector("#hero-status");
const statusDownloads = document.querySelector("#download-status");
const releaseInfo = document.querySelector("#release-info");
const links = [...document.querySelectorAll(".download-link")];
const labels = { android: "Télécharger l’APK", windows: "Télécharger pour Windows" };

function formatSize(bytes) {
  if (!Number.isFinite(bytes) || bytes <= 0) return "";
  const units = ["o", "Ko", "Mo", "Go"];
  let size = bytes;
  let unit = 0;
  while (size >= 1024 && unit < units.length - 1) { size /= 1024; unit += 1; }
  return size.toLocaleString("fr-FR", { maximumFractionDigits: 1 }) + " " + units[unit];
}
async function fileExists(path) {
  try { return (await fetch(path, { method: "HEAD", cache: "no-store" })).ok; }
  catch { return false; }
}
function updatePlatform(platform, release, version) {
  for (const link of links.filter((item) => item.dataset.download === platform)) {
    if (release.available) {
      link.href = release.path;
      link.setAttribute("download", "");
      link.removeAttribute("aria-disabled");
      link.removeAttribute("tabindex");
      link.textContent = labels[platform];
    } else {
      link.removeAttribute("href");
      link.removeAttribute("download");
      link.setAttribute("aria-disabled", "true");
      link.setAttribute("tabindex", "-1");
      link.textContent = "Bientôt disponible";
    }
  }
  const metadata = document.querySelector('[data-meta="' + platform + '"]');
  if (metadata) {
    const kind = platform === "android" ? "APK Android" : "Windows · ZIP";
    const size = release.available ? formatSize(release.size_bytes) : "";
    metadata.textContent = "Version " + version + " · " + kind + (size ? " · " + size : "");
  }
}
async function refreshDownloads() {
  try {
    const manifest = location.protocol === "file:"
      ? window.COLOMBE_RELEASE
      : await fetch("downloads/manifest.json", { cache: "no-store" }).then((response) => {
          if (!response.ok) throw new Error("Manifest indisponible");
          return response.json();
        });
    if (!manifest) throw new Error("Manifest indisponible");
    const entries = Object.entries(manifest.downloads || {});
    const available = await Promise.all(entries.map(async ([platform, release]) => {
      const exists = Boolean(release.available) &&
        (location.protocol === "file:" || await fileExists(release.path));
      const item = Object.assign({}, release, { available: exists });
      updatePlatform(platform, item, manifest.version || "0.1.0");
      return exists;
    }));
    const count = available.filter(Boolean).length;
    if (count === 2) {
      statusHero.textContent = "Les versions Android et Windows sont disponibles.";
      statusDownloads.textContent = "Choisissez votre appareil et téléchargez COLOMBE.";
    } else if (count === 1) {
      statusHero.textContent = "Une version est disponible ; l’autre arrive bientôt.";
      statusDownloads.textContent = "Un téléchargement est disponible. L’autre apparaîtra après son build.";
    } else {
      statusHero.textContent = "Les versions sont en préparation.";
      statusDownloads.textContent = "Les téléchargements apparaîtront après la compilation des applications.";
    }
    if (releaseInfo && manifest.generated_at) {
      const date = new Date(manifest.generated_at);
      releaseInfo.textContent = "Versions " + (manifest.version || "0.1.0") + " · Mise à jour le " +
        date.toLocaleDateString("fr-FR", { day: "numeric", month: "long", year: "numeric" });
    }
  } catch {
    statusHero.textContent = "Les versions sont en préparation.";
    statusDownloads.textContent = "Les téléchargements apparaîtront ici après leur publication.";
    for (const link of links) {
      link.setAttribute("aria-disabled", "true");
      link.setAttribute("tabindex", "-1");
    }
  }
}
const themeSelect = document.querySelector("#theme-select");
if (themeSelect) {
  const themes = ["midnight", "academy", "community"];
  let saved = "midnight";
  try { saved = localStorage.getItem("colombe-theme") || saved; } catch {}
  const applyTheme = (value) => {
    const theme = themes.includes(value) ? value : "midnight";
    document.documentElement.dataset.theme = theme;
    themeSelect.value = theme;
  };
  applyTheme(saved);
  themeSelect.addEventListener("change", () => {
    applyTheme(themeSelect.value);
    try { localStorage.setItem("colombe-theme", themeSelect.value); } catch {}
  });
}
document.documentElement.classList.add("js-enabled");
document.querySelector("#year").textContent = new Date().getFullYear();
for (const element of document.querySelectorAll(".feature-card, .download-card")) element.classList.add("reveal");
if ("IntersectionObserver" in window) {
  const observer = new IntersectionObserver((entries) => {
    for (const entry of entries) if (entry.isIntersecting) {
      entry.target.classList.add("is-visible");
      observer.unobserve(entry.target);
    }
  }, { threshold: 0.12 });
  document.querySelectorAll(".reveal").forEach((element) => observer.observe(element));
} else {
  document.querySelectorAll(".reveal").forEach((element) => element.classList.add("is-visible"));
}
refreshDownloads();
