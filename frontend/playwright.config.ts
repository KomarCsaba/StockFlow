import { defineConfig, devices } from "@playwright/test";

// End-to-end tests against the real stack: Next.js -> Perl API -> PostgreSQL.
//
//   E2E_BASE_URL            frontend to test (default http://localhost:3000)
//   E2E_START_SERVERS=1     start the Perl API and `next start` here (needs a
//                           built frontend and STOCKFLOW_DATABASE_URL)
//   PW_CHROMIUM_EXECUTABLE  use an installed Chrome instead of Playwright's
//
// global-setup reseeds the database, so point it at a disposable one.
const baseURL = process.env.E2E_BASE_URL ?? "http://localhost:3000";
const executablePath = process.env.PW_CHROMIUM_EXECUTABLE;

export default defineConfig({
  testDir: "./e2e",
  globalSetup: "./e2e/global-setup.ts",
  fullyParallel: false,
  workers: 1, // one shared database; specs run in file order
  retries: process.env.CI ? 1 : 0,
  timeout: 30_000,
  expect: { timeout: 7_000 },
  reporter: process.env.CI ? [["list"], ["html", { open: "never" }]] : "list",
  use: {
    baseURL,
    locale: "hu-HU",
    timezoneId: "Europe/Budapest",
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
  },
  projects: [
    {
      name: "chromium",
      use: { ...devices["Desktop Chrome"], viewport: { width: 1440, height: 900 }, launchOptions: { executablePath } },
    },
  ],
  webServer: process.env.E2E_START_SERVERS
    ? [
        {
          command: "cd ../backend && bin/stockflow daemon -l http://127.0.0.1:3001",
          url: "http://127.0.0.1:3001/api/v1/health",
          reuseExistingServer: !process.env.CI,
          timeout: 60_000,
        },
        {
          command: "npm run start -- -p 3000",
          url: baseURL,
          reuseExistingServer: !process.env.CI,
          timeout: 60_000,
        },
      ]
    : undefined,
});
