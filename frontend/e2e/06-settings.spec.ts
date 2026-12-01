import { expect, test } from "@playwright/test";

import { login, logout, toast, USERS } from "./helpers";

test("admin creates a user who can log in, then deactivates them", async ({ browser, page }) => {
  await login(page, USERS.admin);
  await page.goto("/settings");
  await page.getByRole("button", { name: "Új felhasználó" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Teljes név").fill("E2E Teszt Elek");
  await dialog.getByLabel("E-mail").fill("e2e@stockflow.local");
  await dialog.getByLabel("Kezdő jelszó").fill("e2e-jelszo-123");
  await dialog.getByRole("button", { name: "Létrehozás" }).click();
  await expect(toast(page)).toContainText("létrehozva");

  // Az új felhasználó külön böngészőkontextusban jelentkezik be.
  const other = await (await browser.newContext()).newPage();
  await login(other, "e2e@stockflow.local", "e2e-jelszo-123");

  const row = page.getByRole("row", { name: /E2E Teszt Elek/ });
  await row.getByRole("button", { name: /műveletek/ }).click();
  await page.getByRole("menuitem", { name: "Letiltás" }).click();
  await page.getByRole("alertdialog").getByRole("button", { name: "Letiltás" }).click();
  await expect(row.getByText("Letiltva")).toBeVisible();

  // A nyitott sessionje a következő kérésnél megszűnik.
  await other.goto("/products");
  await expect(other).toHaveURL(/\/login/);
});

test("a user changes their own password", async ({ page }) => {
  await login(page, USERS.viewer);
  await page.goto("/settings");
  await page.getByLabel("Jelenlegi jelszó").fill("demo1234");
  await page.getByLabel("Új jelszó", { exact: true }).fill("uj-jelszo-2026");
  await page.getByLabel("Új jelszó még egyszer").fill("uj-jelszo-2026");
  await page.getByRole("button", { name: "Jelszó módosítása" }).click();
  await expect(toast(page)).toContainText("Jelszó módosítva");

  await logout(page);
  await login(page, USERS.viewer, "uj-jelszo-2026");
});
