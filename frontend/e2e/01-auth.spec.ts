import { expect, test } from "@playwright/test";

import { login, logout, USERS } from "./helpers";

test("wrong password is rejected, the right one gets in", async ({ page }) => {
  await page.goto("/");
  await expect(page).toHaveURL(/\/login/);

  await page.getByLabel("E-mail").fill(USERS.staff);
  await page.getByLabel("Jelszó").fill("nem-ez-a-jelszo");
  await page.getByRole("button", { name: "Belépés" }).click();
  await expect(page.getByRole("alert")).toBeVisible();

  await login(page, USERS.staff);
  await expect(page.getByRole("heading", { name: "Dashboard" })).toBeVisible();
  await logout(page);
  await page.goto("/products");
  await expect(page).toHaveURL(/\/login/);
});

test("viewers see data but no write controls", async ({ page }) => {
  await login(page, USERS.viewer);
  await page.goto("/products");
  await expect(page.getByRole("cell", { name: "KEY-002", exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Új termék" })).toHaveCount(0);
  await page.goto("/orders");
  await expect(page.getByText("ORD-2026-040")).toBeVisible();
  await expect(page.getByRole("button", { name: "Új rendelés" })).toHaveCount(0);
});
