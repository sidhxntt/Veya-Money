import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import App from "./App";
import Legal, { type LegalKey } from "./legal/Legal";
import "./styles.css";

/* /legal/privacy, /legal/terms, /legal/disclaimer, /legal/help; everything else is the landing page */
const LEGAL: LegalKey[] = ["privacy", "terms", "disclaimer", "help"];
const path = window.location.pathname.replace(/\/+$/, "");
const legal = path === "/legal" ? "privacy" : LEGAL.find((k) => path === `/legal/${k}`);

createRoot(document.getElementById("root") as HTMLElement).render(
  <StrictMode>
    {legal ? <Legal page={legal} /> : <App />}
  </StrictMode>,
);
