import { useState } from 'react'

function KansoLogo({ size = 28 }) {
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

const DOC_TABS = [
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
        desc: 'Snap any window to left, right, or maximize with Super + Arrows. Pressing Super + Down restores its exact original floating size and position.',
      },
      {
        title: 'Smooth Motion & Blur',
        desc: 'Tuned Hyprland 0.57+ Lua curves with Kawase glass blur, crisp 1px borders, and sub-millisecond socket IPC.',
      },
      {
        title: 'Workspace Flow',
        desc: 'Switch cleanly across 1–9 workspaces with Super + Number or move windows across monitors and spaces effortlessly.',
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
  const [activeTab, setActiveTab] = useState('wm')
  const [copied, setCopied] = useState(false)

  const installCmd = `git clone https://github.com/lexp-hub/Kanso.git\ncd Kanso\n./install.sh`

  const handleCopy = () => {
    navigator.clipboard?.writeText(installCmd)
    setCopied(true)
    setTimeout(() => setCopied(false), 1800)
  }

  const currentTab = DOC_TABS.find((t) => t.id === activeTab) ?? DOC_TABS[0]

  return (
    <div>
      <header className="navbar">
        <div className="container navbar-inner">
          <a href="#" className="brand">
            <KansoLogo size={26} />
            <span>Kanso</span>
          </a>
          <nav className="nav-links">
            <a href="#quickstart">Quick Start</a>
            <a href="#docs">Documentation</a>
            <a href="#keybindings">Keybindings</a>
            <a href="https://github.com/lexp-hub/Kanso" target="_blank" rel="noreferrer">
              GitHub
            </a>
          </nav>
        </div>
      </header>

      <main className="container">
        <section className="hero">
          <div className="hero-badge">
            <span>簡素</span>
            <span>·</span>
            <span>Wayland Desktop Environment</span>
          </div>
          <h1>Simple, fast, and ready for everyday work.</h1>
          <p>
            Kanso is a minimalist Wayland desktop environment that&apos;s built on Hyprland and Quickshell. It combines
            floating-first window management, native Rust and GTK4 apps, a unified settings center, and smooth
            animations in a clean Nord Frost palette. Kanso aims for speed, simplicity, and everyday usability, all
            without the clutter.
          </p>
          <div className="hero-actions">
            <a href="#quickstart" className="btn btn-primary">
              Quick Start
            </a>
            <a
              href="https://github.com/lexp-hub/Kanso"
              target="_blank"
              rel="noreferrer"
              className="btn btn-secondary"
            >
              View on GitHub
            </a>
          </div>
        </section>

        <section id="quickstart" className="section">
          <h2 className="section-title">Quick Start</h2>
          <p className="section-sub">
            To start using Kanso on Fedora, you&apos;ll need just a few minutes. Clone the GitHub repo, run the install
            script to set up the Hyprland compositor, Quickshell shell, and native tools. Then, pick Kanso from your
            display manager when you log in next time. Everything&apos;s preconfigured and ready to go.
          </p>
          <div className="code-box">
            <pre>{installCmd}</pre>
            <button type="button" className="copy-btn" onClick={handleCopy}>
              {copied ? 'Copied' : 'Copy'}
            </button>
          </div>
        </section>

        <section id="docs" className="section">
          <h2 className="section-title">Documentation</h2>
          <p className="section-sub">
            Explore how Kanso organizes window management, native utilities, and system configuration.
          </p>

          <div className="tabs">
            {DOC_TABS.map((tab) => (
              <button
                key={tab.id}
                type="button"
                className={`tab-btn ${activeTab === tab.id ? 'active' : ''}`}
                onClick={() => setActiveTab(tab.id)}
              >
                {tab.label}
              </button>
            ))}
          </div>

          <div key={currentTab.id} className="grid-2 tab-panel">
            {currentTab.items.map((item) => (
              <div key={item.title} className="kanso-card">
                <div className="card-title">{item.title}</div>
                <div className="card-desc">{item.desc}</div>
              </div>
            ))}
          </div>
        </section>

        <section id="keybindings" className="section">
          <h2 className="section-title">Default Keybindings</h2>
          <p className="section-sub">Essential shortcuts to navigate windows and apps right away.</p>
          <div className="kbd-list">
            {KEYBINDINGS.map((kb) => (
              <div key={kb.keys} className="kbd-row">
                <span>{kb.action}</span>
                <span className="kbd-keys">{kb.keys}</span>
              </div>
            ))}
          </div>
        </section>

        <footer className="footer">
          <span>Kanso — Created by lexproj</span>
          <span>MIT License · Built with Hyprland, Quickshell &amp; Rust</span>
        </footer>
      </main>
    </div>
  )
}
