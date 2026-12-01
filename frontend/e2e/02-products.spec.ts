import { expect, test } from "@playwright/test";

import { login, toast, USERS } from "./helpers";

test("create, find and archive a product", async ({ page }) => {
  await login(page, USERS.staff);
  await page.goto("/products");

  await page.getByRole("button", { name: "Új termék" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Cikkszám").fill("e2e-001");
  await dialog.getByLabel("Megnevezés").fill("E2E tesztegér");
  await dialog.getByLabel("Eladási ár").fill("4990");
  await dialog.getByRole("button", { name: /Mentés|Létrehozás/ }).click();
  await expect(toast(page)).toContainText(/létrehozva|mentve/i);

  await page.keyboard.press("Escape");
  await page.getByLabel("Termékek keresése").fill("e2e");
  const row = page.getByRole("row", { name: /E2E-001/ });
  await expect(row).toBeVisible();
  await expect(page.getByRole("row")).toHaveCount(2); // fejléc + a saját termékünk

  await row.getByRole("button", { name: /műveletek/ }).click();
  await page.getByRole("menuitem", { name: "Archiválás" }).click();
  await page.getByRole("alertdialog").getByRole("button", { name: "Archiválás" }).click();
  await expect(toast(page)).toContainText(/archiválva/i);
  await expect(page.getByRole("row", { name: /E2E-001/ })).toHaveCount(0);
});
