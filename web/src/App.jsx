import { useState } from 'react'

function KansoLogo({ size = 26 }) {
  return (
    <svg width={size} height={size} viewBox="0 0 128 128" fill="none" aria-hidden="true">
      <rect x="20" y="16" width="18" height="96" rx="9" fill="#ECEFF4" />
      <path
        d="M50 58L94 18C97.5 14.8 103 15 106.2 18.5C109.4 22 109.2 27.5 105.7 30.7L64 68L105.7 97.3C109.4 100 110.2 105.2 107.5 108.9C104.8 112.6 99.6 113.4 95.9 110.7L50 72C45.5 68.5 45.5 61.5 50 58Z"
        fill="#88C0D0"
      />
    </svg>
  )
}

const PAGES = [
  { id: 'overview', label: 'Overview' },
  { id: 'quickstart', label: 'Quick Start' },
  { id: 'docs', label: 'Documentation' },
  { id: 'keybindings', label: 'Keybindings' },
]

const DOC_CATEGORIES = [
  {
    id: 'wm',
    label: 'Window Management',
    items: [
      {
        title: 'Floating-First Ergonomics',
        desc: 'Every window opens floating and centered by default. No cramped auto-tiling surprises when launching quick tools or dialogs.',
      },
      {
        title: 'Smart Snap & Restore',
        desc: 'Snap any window left, right, or maximized with Super + Arrows. Pressing Super + Down restores its exact original floating geometry.',
      },
      {
        title: 'Smooth Motion & Blur',
        desc: 'Tuned Hyprland 0.57+ Lua curves with Kawase glass blur, crisp 1px borders, and sub-millisecond socket IPC.',
      },
      {
        title: 'Workspace Flow',
        desc: 'Switch cleanly across workspaces 1–9 with Super + Number or move windows across monitors effortlessly.',
      },
    ],
  },
  {
    id: 'apps',
    label: 'Apps & Utilities',
    items: [
      {
        title: 'Kanso Settings (kanso-settings-ui)',
        desc: 'Unified control panel for Network, Bluetooth, Displays & Night Light, Power, Updates, Tablet, and Time & Language.',
      },
      {
        title: 'Kanso Software (kanso-software)',
        desc: 'One universal package manager for RPM (DNF), Flatpak, and Snap — search, install, update, or remove from one window.',
      },
      {
        title: 'Kanso Files (kanso-files)',
        desc: 'Fast file manager with custom bookmarks, disk usage meter, duplicate/cache cleaner, and an optional smart folder organizer.',
      },
      {
        title: 'Kanso Disks & Steam Theme',
        desc: 'Manage drives and partitions with kanso-disks, or customize Steam themes natively with kanso-steam-theme.',
      },
    ],
  },
  {
    id: 'config',
    label: 'Configuration',
    items: [
      {
        title: 'Hyprland Lua Config',
        desc: 'System-wide compositor rules, animations, and keybindings live cleanly in /etc/kanso/hypr/kanso.lua.',
      },
      {
        title: 'Quickshell Desktop Shell',
        desc: 'Topbar, Dash, Control Center, and Settings live in ~/.config/quickshell/ii/ for instant live-reloading edits.',
      },
      {
        title: 'Unified Rust Core',
        desc: 'The kanso binary handles window tiling/snapping IPC and native GTK4/VTE4 utilities with minimal RAM overhead.',
      },
      {
        title: 'GDM Session Integration',
        desc: 'Installs a clean Wayland session entry so you can pick Kanso directly from your login screen alongside GNOME.',
      },
    ],
  },
]

const KEYBINDINGS = [
  { keys: 'Super + Return', action: 'Open Kanso Terminal' },
  { keys: 'Super + E', action: 'Open Kanso Files' },
  { keys: 'Super + Space', action: 'Toggle App Launcher / Dash' },
  { keys: 'Super + Left / Right', action: 'Snap window left or right' },
  { keys: 'Super + Up / Down', action: 'Maximize or restore floating geometry' },
  { keys: 'Super + Q', action: 'Close active window' },
  { keys: 'Super + 1..9', action: 'Switch workspace' },
]

export default function App() {
  const [activePage, setActivePage] = useState('overview')
  const [activeDocCat, setActiveDocCat] = useState('wm')
  const [copiedId, setCopiedId] = useState('')

  const copyText = (id, text) => {
    navigator.clipboard?.writeText(text)
    setCopiedId(id)
    setTimeout(() => setCopiedId(''), 1800)
  }

  const currentDoc = DOC_CATEGORIES.find((c) => c.id === activeDocCat) ?? DOC_CATEGORIES[0]

  return (
    <>
      <header className="navbar">
        <div className="container navbar-inner">
          <button type="button" className="brand" onClick={() => setActivePage('overview')}>
            <KansoLogo size={26} />
            <span>Kanso</span>
          </button>

          <nav className="nav-tabs" aria-label="Main navigation">
            {PAGES.map((p) => (
              <button
                key={p.id}
                type="button"
                className={`nav-tab ${activePage === p.id ? 'active' : ''}`}
                onClick={() => setActivePage(p.id)}
              >
                {p.label}
              </button>
            ))}
          </nav>

          <a
            href="https://github.com/lexp-hub/Kanso"
            target="_blank"
            rel="noreferrer"
            className="gh-link"
          >
            GitHub
          </a>
        </div>
      </header>

      <main className="container">
        {activePage === 'overview' && (
          <div key="overview" className="page-stage">
            <section className="hero">
              <div className="hero-badge">
                <span>簡素</span>
                <span>·</span>
                <span>Fedora Kanso DE</span>
              </div>
              <h1>Simple, fast, and ready for everyday work.</h1>
              <p>
                Kanso is a minimalist Wayland desktop environment that&apos;s built on Hyprland and Quickshell. It
                combines floating-first window management, native Rust and GTK4 apps, a unified settings center, and
                smooth animations in a clean Nord Frost palette. Kanso aims for speed, simplicity, and everyday
                usability, all without the clutter.
              </p>
              <div className="hero-actions">
                <button type="button" className="btn btn-primary" onClick={() => setActivePage('quickstart')}>
                  Quick Start
                </button>
                <button type="button" className="btn btn-secondary" onClick={() => setActivePage('docs')}>
                  Read Documentation
                </button>
              </div>
            </section>

            <div className="grid-2">
              <div className="kanso-card">
                <div className="card-title">Floating-First Ergonomics</div>
                <div className="card-desc">
                  Windows open centered and floating by default, with instant edge snapping and geometry restore.
                </div>
              </div>
              <div className="kanso-card">
                <div className="card-title">Unified Rust &amp; GTK4 Apps</div>
                <div className="card-desc">
                  Lightweight native terminal, file manager, editor, and system utilities built into a single binary.
                </div>
              </div>
              <div className="kanso-card">
                <div className="card-title">Quickshell Control Center</div>
                <div className="card-desc">
                  Cohesive Settings, Topbar, Dash, Software Manager, and Disks Manager designed for clarity.
                </div>
              </div>
              <div className="kanso-card">
                <div className="card-title">Hyprland 0.57+ Lua Runtime</div>
                <div className="card-desc">
                  Kawase glass blur, smooth curves, and clean `.socket.sock` IPC out of the box.
                </div>
              </div>
            </div>
          </div>
        )}

        {activePage === 'quickstart' && (
          <div key="quickstart" className="page-stage">
            <h1 className="page-title">Quick Start</h1>
            <p className="page-sub">
              To start using Kanso on Fedora, you&apos;ll need just a few minutes. Clone the GitHub repo, run the
              install script to set up the Hyprland compositor, Quickshell shell, and native tools. Then, pick Kanso
              from your display manager when you log in next time. Everything&apos;s preconfigured and ready to go.
            </p>

            <div className="steps-list">
              <div className="kanso-card">
                <div className="step-header">Step 1 · Clone the repository</div>
                <div className="card-desc">Download the Kanso source tree, scripts, and compositor configs.</div>
                <div className="code-box">
                  <pre>git clone https://github.com/lexp-hub/Kanso.git &amp;&amp; cd Kanso</pre>
                  <button
                    type="button"
                    className="copy-btn"
                    onClick={() => copyText('step1', 'git clone https://github.com/lexp-hub/Kanso.git && cd Kanso')}
                  >
                    {copiedId === 'step1' ? 'Copied' : 'Copy'}
                  </button>
                </div>
              </div>

              <div className="kanso-card">
                <div className="step-header">Step 2 · Run the installer</div>
                <div className="card-desc">
                  Compiles the Rust binary, installs the Hyprland Lua config, Quickshell shell, and GDM session entry.
                </div>
                <div className="code-box">
                  <pre>./install.sh</pre>
                  <button type="button" className="copy-btn" onClick={() => copyText('step2', './install.sh')}>
                    {copiedId === 'step2' ? 'Copied' : 'Copy'}
                  </button>
                </div>
              </div>

              <div className="kanso-card">
                <div className="step-header">Step 3 · Log into Kanso</div>
                <div className="card-desc">
                  Log out of your current session, select <strong>Kanso</strong> in GDM, and sign in.
                </div>
              </div>
            </div>
          </div>
        )}

        {activePage === 'docs' && (
          <div key="docs" className="page-stage">
            <h1 className="page-title">Documentation</h1>
            <p className="page-sub">
              Explore how Kanso organizes window management, native utilities, and system configuration.
            </p>

            <div className="docs-layout">
              <aside className="docs-sidebar">
                {DOC_CATEGORIES.map((cat) => (
                  <button
                    key={cat.id}
                    type="button"
                    className={`doc-cat-btn ${activeDocCat === cat.id ? 'active' : ''}`}
                    onClick={() => setActiveDocCat(cat.id)}
                  >
                    {cat.label}
                  </button>
                ))}
              </aside>

              <div key={currentDoc.id} className="grid-2 docs-panel">
                {currentDoc.items.map((item) => (
                  <div key={item.title} className="kanso-card">
                    <div className="card-title">{item.title}</div>
                    <div className="card-desc">{item.desc}</div>
                  </div>
                ))}
              </div>
            </div>
          </div>
        )}

        {activePage === 'keybindings' && (
          <div key="keybindings" className="page-stage">
            <h1 className="page-title">Default Keybindings</h1>
            <p className="page-sub">Essential shortcuts to navigate windows, workspaces, and apps right away.</p>
            <div className="kbd-list">
              {KEYBINDINGS.map((kb) => (
                <div key={kb.keys} className="kbd-row">
                  <span>{kb.action}</span>
                  <span className="kbd-keys">{kb.keys}</span>
                </div>
              ))}
            </div>
          </div>
        )}
      </main>

      <footer className="footer">
        <div className="container footer-inner">
          <span>Kanso — Created by lexproj</span>
          <span>MIT License · Hyprland, Quickshell &amp; Rust</span>
        </div>
      </footer>
    </>
  )
}
