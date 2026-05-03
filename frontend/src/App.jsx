import React, { createContext, useContext, useState } from 'react';
import { Routes, Route, Navigate } from 'react-router-dom';
import LoginPage from './pages/LoginPage.jsx';
import SecurityCheckPage from './pages/SecurityCheckPage.jsx';
import AlertPage from './pages/AlertPage.jsx';
import DrivePage from './pages/DrivePage.jsx';

// ─── Auth Context ────────────────────────────────────────────────────────────
export const AuthContext = createContext(null);
export const useAuth = () => useContext(AuthContext);

export default function App() {
  const [authState, setAuthState] = useState({
    user: null,
    behaviorPayload: null,
    idsResult: null,
  });

  return (
    <AuthContext.Provider value={{ authState, setAuthState }}>
      <Routes>
        <Route path="/" element={<Navigate to="/login" replace />} />
        <Route path="/login" element={<LoginPage />} />
        <Route path="/security-check" element={<SecurityCheckPage />} />
        <Route path="/alert" element={<AlertPage />} />
        <Route path="/drive" element={<DrivePage />} />
        <Route path="*" element={<Navigate to="/login" replace />} />
      </Routes>
    </AuthContext.Provider>
  );
}
