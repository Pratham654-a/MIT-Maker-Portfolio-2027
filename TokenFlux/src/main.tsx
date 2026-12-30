import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './index.css';
import App from './App';
import { ExperimentProvider } from './store/ExperimentContext';

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <ExperimentProvider>
      <App />
    </ExperimentProvider>
  </StrictMode>,
);
