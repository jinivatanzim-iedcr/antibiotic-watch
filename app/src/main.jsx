import React from 'react'
import { createRoot } from 'react-dom/client'
import './styles.css'
import App from './App.jsx'
import { boot } from './store/store.js'
import { registerSW } from 'virtual:pwa-register'
if (!window.Capacitor?.isNativePlatform?.() && 'serviceWorker' in navigator) { try { registerSW({ immediate: true, onRegisterError() {} }) } catch { /* offline caching unavailable here */ } }
boot()
createRoot(document.getElementById('root')).render(<App />)
