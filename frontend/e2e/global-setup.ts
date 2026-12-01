import { execFileSync } from "node:child_process";
import path from "node:path";

// Minden futás ugyanabból a determinisztikus demóadat-állapotból indul.
export default function globalSetup() {
  if (process.env.E2E_SKIP_SEED) return;
  if (!process.env.STOCKFLOW_DATABASE_URL) {
    throw new Error("Set STOCKFLOW_DATABASE_URL (a disposable database) or E2E_SKIP_SEED=1.");
  }
  const backend = path.resolve(__dirname, "../../backend");
  execFileSync("bin/stockflow", ["migrate"], { cwd: backend, stdio: "inherit" });
  execFileSync("bin/stockflow", ["seed", "--reset"], { cwd: backend, stdio: "inherit" });
}
