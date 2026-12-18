(() => {
  const cfg = window.TOUCHPAD_CONFIG || {};

  function resolveRepo() {
    let owner = cfg.githubOwner || "";
    let repo = cfg.githubRepo || "";
    const host = window.location.hostname || "";
    if (host.endsWith(".github.io")) {
      owner = host.split(".")[0];
      const segs = window.location.pathname.split("/").filter(Boolean);
      if (segs.length > 0) repo = segs[0];
    }
    const configured = owner && repo && !owner.includes("YOUR_GITHUB_USERNAME");
    return { owner, repo, configured };
  }

  // Interactive Touchpad Demo
  const ZONES = {
    left: {
      kicker: "Left Edge · Complete Vertical Slider",
      title: "Screen Brightness",
      desc: "Slide up or down anywhere along the full left edge to adjust display brightness relative to your current level—with zero jump on touchdown.",
      tags: ["Shows MacBook HUD", "Force Touch Detents", "Adjustable Edge Size"]
    },
    right: {
      kicker: "Right Edge · Complete Vertical Slider",
      title: "System Volume",
      desc: "Slide up or down along the full right edge to adjust volume smoothly. Automatically unmutes when raising volume above zero.",
      tags: ["Shows MacBook HUD", "CoreAudio Native", "Custom Sensitivity"]
    },
    top: {
      kicker: "Top Edge · Complete Horizontal Slider",
      title: "Track Slider",
      desc: "Slide left or right to scrub forward or backward through the playing track proportionally to your slide speed, or switch to Next/Prev Track mode.",
      tags: ["Proportional Scrubbing", "Track HUD", "MediaRemote Native"]
    },
    bottom: {
      kicker: "Bottom Edge · Complete Horizontal Slider",
      title: "App Switcher",
      desc: "Slide along the bottom edge to cycle through running apps in most-recently-used order, previewing them in a native switcher bar before releasing to switch.",
      tags: ["MRU Order", "Fast Stepping", "Translucent HUD"]
    },
    tl: {
      kicker: "Top-Left Corner · Double-Tap Only",
      title: "Screenshot",
      desc: "Double-tap the top-left corner to capture an interactive selection, clipboard screenshot, full screen, or open the macOS Screenshot toolbar.",
      tags: ["Double-Tap Only", "Single Tap = Normal Click", "Configurable Mode"]
    },
    tr: {
      kicker: "Top-Right Corner · Double-Tap Only",
      title: "Play / Pause",
      desc: "Double-tap the top-right corner to play or pause Music, Spotify, YouTube, or any active media player.",
      tags: ["Double-Tap Only", "Haptic Click", "HUD Badge"]
    },
    bl: {
      kicker: "Bottom-Left Corner · Double-Tap Only",
      title: "Mute Audio",
      desc: "Double-tap the bottom-left corner to toggle system audio mute with the native MacBook mute HUD.",
      tags: ["Double-Tap Only", "MacBook Mute HUD", "Instant Toggle"]
    },
    br: {
      kicker: "Bottom-Right Corner · Double-Tap Only",
      title: "Custom Shortcut",
      desc: "Assign any custom keyboard shortcut (like ⌘W, ⌘T, ⌃→), Mission Control, Show Desktop, or Lock Screen to any corner.",
      tags: ["Built-in Key Recorder", "Double-Tap Only", "Palm & Typing Safe"]
    }
  };

  const zoneButtons = document.querySelectorAll("[data-zone]");
  const inspKicker = document.getElementById("insp-kicker");
  const inspTitle = document.getElementById("insp-title");
  const inspDesc = document.getElementById("insp-desc");
  const inspMeta = document.getElementById("insp-meta");

  zoneButtons.forEach((btn) => {
    btn.addEventListener("click", () => {
      zoneButtons.forEach((b) => b.classList.remove("is-selected"));
      btn.classList.add("is-selected");
      const data = ZONES[btn.dataset.zone];
      if (!data) return;
      inspKicker.textContent = data.kicker;
      inspTitle.textContent = data.title;
      inspDesc.textContent = data.desc;
      inspMeta.innerHTML = data.tags.map((t) => `<span class="tag">${t}</span>`).join("");
    });
  });

  // GitHub Releases & Download Wiring
  const { owner, repo, configured } = resolveRepo();
  const repoUrl = configured ? `https://github.com/${owner}/${repo}` : "#releases";
  const latestZipUrl = configured ? `${repoUrl}/releases/latest/download/TouchPad-macOS.zip` : "#releases";
  const latestDmgUrl = configured ? `${repoUrl}/releases/latest/download/TouchPad-macOS.dmg` : "#releases";

  const heroZip = document.getElementById("hero-download-zip");
  const heroDmg = document.getElementById("hero-download-dmg");
  const navDownload = document.getElementById("nav-download-btn");
  const heroGitHub = document.getElementById("hero-github-link");
  const footerGitHub = document.getElementById("footer-github-link");
  const versionPill = document.getElementById("latest-version-pill");
  const downloadMeta = document.getElementById("hero-download-meta");
  const releasesList = document.getElementById("releases-list");

  if (configured) {
    heroZip.href = latestZipUrl;
    heroDmg.href = latestDmgUrl;
    navDownload.href = latestZipUrl;
    heroGitHub.href = repoUrl;
    footerGitHub.href = repoUrl;
    loadGitHubReleases(owner, repo);
  }

  async function loadGitHubReleases(ownerName, repoName) {
    try {
      const res = await fetch(`https://api.github.com/repos/${ownerName}/${repoName}/releases?per_page=8`);
      if (!res.ok) return;
      const releases = await res.json();
      if (!Array.isArray(releases) || releases.length === 0) return;

      const latest = releases[0];
      const latestTag = latest.tag_name || `v${cfg.fallbackVersion || "1.0.0"}`;
      versionPill.textContent = `Latest Version · ${latestTag} · macOS 14+`;

      const zipAsset = (latest.assets || []).find((a) => a.name.endsWith(".zip"));
      const dmgAsset = (latest.assets || []).find((a) => a.name.endsWith(".dmg"));
      if (zipAsset) {
        heroZip.href = zipAsset.browser_download_url;
        navDownload.href = zipAsset.browser_download_url;
        const sizeMB = (zipAsset.size / (1024 * 1024)).toFixed(1);
        downloadMeta.textContent = `${zipAsset.name} (${sizeMB} MB)`;
      }
      if (dmgAsset) {
        heroDmg.href = dmgAsset.browser_download_url;
      }

      releasesList.innerHTML = releases
        .map((rel, idx) => {
          const date = rel.published_at ? new Date(rel.published_at).toLocaleDateString(undefined, {
            year: "numeric",
            month: "short",
            day: "numeric"
          }) : "";
          const badge = idx === 0 ? `<span class="tag tag-accent">Latest</span>` : "";
          const assetLinks = (rel.assets || [])
            .filter((a) => a.name.endsWith(".zip") || a.name.endsWith(".dmg"))
            .map((a) => {
              const mb = (a.size / (1024 * 1024)).toFixed(1);
              return `<a class="btn btn-secondary btn-sm" href="${a.browser_download_url}">Download ${a.name} (${mb} MB)</a>`;
            })
            .join("");
          const notes = (rel.body || "Release notes available on GitHub.").replace(/</g, "&lt;").replace(/>/g, "&gt;");
          return `
            <article class="release-card">
              <div class="release-top">
                <div>${badge}<strong class="release-title">${rel.name || rel.tag_name}</strong></div>
                <span class="release-date">${date}</span>
              </div>
              <p class="release-notes">${notes}</p>
              <div class="release-downloads">
                ${assetLinks || `<a class="btn btn-secondary btn-sm" href="${rel.html_url}" target="_blank" rel="noopener">View Release on GitHub</a>`}
              </div>
            </article>
          `;
        })
        .join("");
    } catch {
      // Keep fallback UI cleanly if offline or rate-limited
    }
  }
})();
