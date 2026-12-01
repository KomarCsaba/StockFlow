import { expect, test } from "@playwright/test";

import { login, USERS } from "./helpers";

test("dashboard and reports show live figures and export CSV", async ({ page }) => {
  await login(page, USERS.viewer);
  await expect(page.getByText(/Bevétel, utolsó 30 nap/)).toBeVisible();
  await expect(page.locator(".recharts-bar-rectangle").first()).toBeVisible();

  await page.goto("/reports");
  await expect(page.getByRole("heading", { name: "Értékesítés" })).toBeVisible();
  await expect(page.getByText("Legtöbb bevételt hozó termékek")).toBeVisible();

  const download = page.waitForEvent("download");
  await page.getByRole("link", { name: "Értékesítés CSV" }).click();
  const file = await download;
  expect(file.suggestedFilename()).toMatch(/^ertekesites_\d{4}-\d{2}-\d{2}_\d{4}-\d{2}-\d{2}\.csv$/);
  const text = await (await file.createReadStream()).toArray();
  expect(Buffer.concat(text).toString("utf8")).toContain('"Cikkszám";"Termék"');
});
