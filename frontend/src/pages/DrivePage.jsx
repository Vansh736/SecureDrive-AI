import React, { useState, useRef, useCallback, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import {
  HardDrive, Search, Upload, Grid3X3, List,
  Folder, FileText, FileImage, FileVideo, FileArchive,
  Download, Trash2, Star, Clock, Trash, LogOut,
  CheckCircle, XCircle, Info, Plus, Brain, Shield, Cpu, Zap
} from 'lucide-react';
import { useAuth } from '../App.jsx';
import { getUserSessionCount, clearUserSessions } from '../api.js';
import './DrivePage.css';

/* ── Helpers ──────────────────────────────────────────────── */
const fmtBytes = (b) => {
  if (b < 1024) return `${b} B`;
  if (b < 1024 ** 2) return `${(b / 1024).toFixed(1)} KB`;
  return `${(b / 1024 ** 2).toFixed(1)} MB`;
};
const fmtDate = (d) => d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });

function fileIcon(name) {
  const ext = name.split('.').pop().toLowerCase();
  if (['jpg','jpeg','png','gif','webp','svg'].includes(ext))
    return { Icon: FileImage, color: '#34d399', bg: 'rgba(52,211,153,0.12)' };
  if (['mp4','mov','avi','mkv'].includes(ext))
    return { Icon: FileVideo, color: '#f472b6', bg: 'rgba(244,114,182,0.12)' };
  if (['zip','rar','7z','tar','gz'].includes(ext))
    return { Icon: FileArchive, color: '#fb923c', bg: 'rgba(251,146,60,0.12)' };
  return { Icon: FileText, color: '#60a5fa', bg: 'rgba(96,165,250,0.12)' };
}

/* ── Demo data ────────────────────────────────────────────── */
const DEMO_FILES = [
  { id: 1, name: 'Project Report.pdf',  size: 2_410_000, modified: new Date('2024-03-10'), starred: true },
  { id: 2, name: 'Team Photo.jpg',      size: 4_200_000, modified: new Date('2024-03-15'), starred: false },
  { id: 3, name: 'Demo Video.mp4',      size: 18_000_000, modified: new Date('2024-03-18'), starred: false },
  { id: 4, name: 'Backup Archive.zip',  size: 52_000,    modified: new Date('2024-02-28'), starred: false },
  { id: 5, name: 'Meeting Notes.txt',   size: 8_200,     modified: new Date('2024-03-20'), starred: true },
];

const FOLDERS = [
  { id: 'f1', name: 'Documents', color: '#60a5fa', bg: 'rgba(96,165,250,0.12)' },
  { id: 'f2', name: 'Photos',    color: '#34d399', bg: 'rgba(52,211,153,0.12)' },
  { id: 'f3', name: 'Work',      color: '#a78bfa', bg: 'rgba(167,139,250,0.12)' },
];

const NAVS = [
  { id: 'my-drive', label: 'My Drive', Icon: HardDrive },
  { id: 'recent',   label: 'Recent',   Icon: Clock },
  { id: 'starred',  label: 'Starred',  Icon: Star },
  { id: 'trash',    label: 'Trash',    Icon: Trash },
];

const MIN_SESSIONS = 5;

/* ── Toast ──────────────────────────────────────────────── */
function Toast({ toasts }) {
  return (
    <div className="toast-wrap">
      {toasts.map((t) => (
        <div key={t.id} className={`toast ${t.type}`}>
          {t.type === 'success' && <CheckCircle size={16} color="var(--success)" />}
          {t.type === 'error'   && <XCircle     size={16} color="var(--danger-light)" />}
          {t.type === 'info'    && <Info        size={16} color="var(--primary-light)" />}
          {t.message}
        </div>
      ))}
    </div>
  );
}

/* ── AI Learning Status Widget ────────────────────────────── */
function AIStatusWidget({ username, sessionCount, onReset }) {
  const isActive = sessionCount >= MIN_SESSIONS;
  const progress = Math.min((sessionCount / MIN_SESSIONS) * 100, 100);

  return (
    <div className={`ai-widget ${isActive ? 'active' : 'learning'}`}>
      <div className="ai-widget-header">
        <div className="ai-widget-icon">
          {isActive ? <Brain size={16} /> : <Zap size={16} />}
        </div>
        <div className="ai-widget-title">
          <span className="ai-widget-name">Personal Behavior AI</span>
          <span className={`ai-widget-badge ${isActive ? 'on' : 'off'}`}>
            {isActive ? 'ACTIVE' : 'LEARNING'}
          </span>
        </div>
      </div>

      {!isActive ? (
        <>
          <p className="ai-widget-desc">
            Log in <strong>{MIN_SESSIONS - sessionCount}</strong> more time{MIN_SESSIONS - sessionCount !== 1 ? 's' : ''} to activate your personal anomaly detection.
          </p>
          <div className="ai-progress-wrap">
            <div className="ai-progress-bar" style={{ width: `${progress}%` }} />
          </div>
          <div className="ai-progress-label">
            {sessionCount} / {MIN_SESSIONS} sessions recorded
          </div>
        </>
      ) : (
        <>
          <p className="ai-widget-desc">
            Your AI has learned your patterns from <strong>{sessionCount}</strong> sessions.
            It will now alert you if your login behavior changes significantly.
          </p>
          <div className="ai-feature-row">
            <div className="ai-feature-pill"><Clock size={11} /> Login Hours</div>
            <div className="ai-feature-pill"><Shield size={11} /> IP Reputation</div>
            <div className="ai-feature-pill"><Cpu size={11} /> Browser</div>
          </div>
        </>
      )}

      <button className="ai-reset-btn" onClick={onReset}>
        Reset learning data
      </button>
    </div>
  );
}

/* ── Main Component ─────────────────────────────────────── */
export default function DrivePage() {
  const navigate = useNavigate();
  const { authState, setAuthState } = useAuth();
  const fileInputRef = useRef(null);

  const [files,    setFiles]    = useState(DEMO_FILES);
  const [query,    setQuery]    = useState('');
  const [view,     setView]     = useState('list');
  const [nav,      setNav]      = useState('my-drive');
  const [dragging, setDragging] = useState(false);
  const [toasts,   setToasts]   = useState([]);
  const [sessions, setSessions] = useState(0);
  const toastId = useRef(0);

  const username     = authState?.user?.username ?? 'User';
  const avatarLetter = username.charAt(0).toUpperCase();

  const usedBytes = files.reduce((s, f) => s + f.size, 0);
  const totalGB   = 15;
  const usagePct  = Math.min((usedBytes / (totalGB * 1024 ** 3)) * 100, 100).toFixed(1);

  // Load session count on mount and after login
  useEffect(() => {
    if (!authState?.user) { navigate('/login', { replace: true }); return; }
    setSessions(getUserSessionCount(username));

    // Notify if learning was blocked for safety
    const res = authState?.idsResult;
    if (res && !res.is_safe_learning && res.prediction === 0) {
      setTimeout(() => {
        toast(`Safe-Learning: Login not added to profile — Reason: ${res.learning_blocked_reason ?? 'Unknown'}`, 'info');
      }, 800);
    }
  }, [username]); // eslint-disable-line

  /* Toast */
  const toast = useCallback((message, type = 'info') => {
    const id = ++toastId.current;
    setToasts((p) => [...p, { id, message, type }]);
    setTimeout(() => setToasts((p) => p.filter((t) => t.id !== id)), 3000);
  }, []);

  /* Upload */
  const processFiles = (list) => {
    const added = Array.from(list).map((f) => ({
      id: Date.now() + Math.random(),
      name: f.name, size: f.size, modified: new Date(), starred: false,
    }));
    setFiles((p) => [...p, ...added]);
    toast(`${added.length} file(s) uploaded`, 'success');
  };

  const onFileInput = (e) => { if (e.target.files?.length) processFiles(e.target.files); e.target.value = ''; };
  const onDrop      = (e) => { e.preventDefault(); setDragging(false); if (e.dataTransfer.files?.length) processFiles(e.dataTransfer.files); };
  const onDragOver  = (e) => { e.preventDefault(); setDragging(true); };

  /* Download (mock) */
  const download = (file) => {
    const blob = new Blob([`SecureDrive file: ${file.name}`], { type: 'text/plain' });
    const url  = URL.createObjectURL(blob);
    const a    = document.createElement('a');
    a.href = url; a.download = file.name; a.click();
    URL.revokeObjectURL(url);
    toast(`Downloading "${file.name}"`, 'info');
  };

  /* Delete */
  const remove = (id) => {
    const f = files.find((x) => x.id === id);
    setFiles((p) => p.filter((x) => x.id !== id));
    toast(`"${f?.name}" moved to trash`, 'info');
  };

  /* Star */
  const toggleStar = (id) =>
    setFiles((p) => p.map((f) => (f.id === id ? { ...f, starred: !f.starred } : f)));

  /* Logout */
  const logout = () => {
    setAuthState({ user: null, behaviorPayload: null, idsResult: null });
    navigate('/login', { replace: true });
  };

  /* Reset AI learning */
  const resetLearning = () => {
    clearUserSessions(username);
    setSessions(0);
    toast('AI learning data cleared — will re-learn from next login', 'info');
  };

  /* Filtered list */
  const filtered  = files.filter((f) => f.name.toLowerCase().includes(query.toLowerCase()));
  const displayed = nav === 'starred' ? filtered.filter((f) => f.starred) : nav === 'trash' ? [] : filtered;

  return (
    <div className="dr-root">

      {/* ── Top bar ── */}
      <header className="dr-topbar">
        <div className="dr-topbar-logo">
          <HardDrive size={22} />
          <span className="dr-topbar-logo-name">SecureDrive</span>
        </div>

        <div className="dr-search">
          <span className="dr-search-icon"><Search size={16} /></span>
          <input
            className="dr-search-input"
            placeholder="Search…"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
          />
        </div>

        <div className="dr-avatar" onClick={logout} title={`Logout (${username})`}>
          {avatarLetter}
        </div>
      </header>

      {/* ── Body ── */}
      <div className="dr-body">

        {/* Desktop sidebar */}
        <aside className="dr-sidebar">
          <button className="sidebar-upload-btn" onClick={() => fileInputRef.current?.click()}>
            <Upload size={18} /> Upload Files
          </button>

          <ul className="desk-nav">
            {NAVS.map(({ id, label, Icon }) => (
              <li key={id} className={`desk-nav-item ${nav === id ? 'active' : ''}`} onClick={() => setNav(id)}>
                <Icon size={18} /> {label}
              </li>
            ))}
            <li className="desk-nav-item" onClick={logout} style={{ color: 'var(--danger-light)' }}>
              <LogOut size={18} /> Logout
            </li>
          </ul>

          {/* Storage bar */}
          <div className="sidebar-storage">
            <div className="storage-head">
              <span>Storage</span>
              <span>{fmtBytes(usedBytes)} / {totalGB} GB</span>
            </div>
            <div className="storage-bar">
              <div className="storage-fill" style={{ width: `${usagePct}%` }} />
            </div>
          </div>

          {/* AI Learning Status — sidebar version */}
          <div className="sidebar-ai">
            <AIStatusWidget username={username} sessionCount={sessions} onReset={resetLearning} />
          </div>
        </aside>

        {/* Main content */}
        <main className="dr-content">

          {/* AI Learning Status — mobile banner (shown above content on phone) */}
          <div className="mobile-ai-banner">
            <AIStatusWidget username={username} sessionCount={sessions} onReset={resetLearning} />
          </div>

          {/* Upload zone */}
          <div
            className={`upload-zone ${dragging ? 'dragging' : ''}`}
            onDrop={onDrop}
            onDragOver={onDragOver}
            onDragLeave={() => setDragging(false)}
            onClick={() => fileInputRef.current?.click()}
          >
            <Upload size={30} />
            <p className="upload-zone-text">
              <strong>Tap to upload</strong> or drag & drop
            </p>
          </div>
          <input ref={fileInputRef} type="file" multiple style={{ display: 'none' }} onChange={onFileInput} />

          {/* Quick folders */}
          {nav === 'my-drive' && (
            <>
              <div className="sec-label">Quick Access</div>
              <div className="quick-grid">
                {FOLDERS.map((folder) => (
                  <div key={folder.id} className="quick-card">
                    <div className="quick-card-icon" style={{ background: folder.bg }}>
                      <Folder size={22} style={{ color: folder.color }} />
                    </div>
                    <span className="quick-card-name">{folder.name}</span>
                  </div>
                ))}
              </div>
            </>
          )}

          {/* Content header */}
          <div className="content-header">
            <span className="content-title">
              {nav === 'my-drive' ? 'My Drive' : nav === 'recent' ? 'Recent' : nav === 'starred' ? 'Starred' : 'Trash'}
            </span>
            <div className="view-toggle">
              <button className={`vtbtn ${view === 'list' ? 'active' : ''}`} onClick={() => setView('list')}><List size={16} /></button>
              <button className={`vtbtn ${view === 'grid' ? 'active' : ''}`} onClick={() => setView('grid')}><Grid3X3 size={16} /></button>
            </div>
          </div>

          {/* Empty state */}
          {displayed.length === 0 && (
            <div className="empty-state">
              {nav === 'trash' ? <Trash size={48} /> : <HardDrive size={48} />}
              <p className="empty-state-title">
                {nav === 'trash' ? 'Trash is empty' : nav === 'starred' ? 'No starred files' : query ? 'No files match' : 'No files yet'}
              </p>
              {!query && nav === 'my-drive' && <p className="empty-state-sub">Tap the upload zone to get started</p>}
            </div>
          )}

          {/* List view */}
          {view === 'list' && displayed.length > 0 && (
            <table className="file-table">
              <thead>
                <tr>
                  <th>Name</th>
                  <th className="col-date">Modified</th>
                  <th className="col-size">Size</th>
                  <th></th>
                </tr>
              </thead>
              <tbody>
                {displayed.map((file) => {
                  const { Icon, color, bg } = fileIcon(file.name);
                  return (
                    <tr key={file.id}>
                      <td>
                        <div className="file-name-cell">
                          <div className="file-icon-wrap" style={{ background: bg }}><Icon size={18} style={{ color }} /></div>
                          <span className="file-name-text">{file.name}</span>
                        </div>
                      </td>
                      <td className="file-meta-text col-date">{fmtDate(file.modified)}</td>
                      <td className="file-meta-text col-size">{fmtBytes(file.size)}</td>
                      <td>
                        <div className="row-actions">
                          <button className="row-action-btn" onClick={() => toggleStar(file.id)}>
                            <Star size={14} fill={file.starred ? '#f59e0b' : 'none'} color={file.starred ? '#f59e0b' : undefined} />
                          </button>
                          <button className="row-action-btn" onClick={() => download(file)}><Download size={14} /></button>
                          <button className="row-action-btn danger" onClick={() => remove(file.id)}><Trash2 size={14} /></button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}

          {/* Grid view */}
          {view === 'grid' && displayed.length > 0 && (
            <div className="file-grid">
              {displayed.map((file) => {
                const { Icon, color, bg } = fileIcon(file.name);
                return (
                  <div key={file.id} className="file-grid-card">
                    <div className="file-grid-preview" style={{ background: bg }}><Icon size={36} style={{ color }} /></div>
                    <div className="file-grid-info">
                      <div className="file-grid-name" title={file.name}>{file.name}</div>
                      <div className="file-grid-size">{fmtBytes(file.size)}</div>
                    </div>
                    <div className="grid-actions">
                      <button className="grid-action" onClick={() => download(file)}><Download size={13} /></button>
                      <button className="grid-action danger" onClick={() => remove(file.id)}><Trash2 size={13} /></button>
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </main>
      </div>

      {/* ── Bottom nav (mobile) ── */}
      <nav className="dr-bottom-nav">
        <div className="bottom-nav-items">
          {NAVS.map(({ id, label, Icon }) => (
            <div key={id} className={`bnav-item ${nav === id ? 'active' : ''}`} onClick={() => setNav(id)}>
              <Icon size={22} />
              <span className="bnav-label">{label}</span>
            </div>
          ))}
          <div className="bnav-item" onClick={logout} style={{ color: 'var(--danger-light)' }}>
            <LogOut size={22} />
            <span className="bnav-label">Logout</span>
          </div>
        </div>
      </nav>

      {/* ── FAB ── */}
      <button className="dr-fab" onClick={() => fileInputRef.current?.click()} aria-label="Upload files">
        <Plus size={24} />
      </button>

      <Toast toasts={toasts} />
    </div>
  );
}
