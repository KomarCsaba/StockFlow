import { expect, test } from "@playwright/test";

import { login, pickProduct, toast, USERS } from "./helpers";

test("transfer refuses more than the free stock, then moves it", async ({ page }) => {
  await login(page, USERS.staff);
  await page.goto("/warehouses");

  await page.getByRole("button", { name: "Áthelyezés" }).click();
  const dialog = page.getByRole("dialog");
  await pickProduct(page, "op-line-0", "NET-013");
  await dialog.getByLabel("Mennyiség").fill("99999");
  await dialog.getByRole("button", { name: "Áthelyezés rögzítése" }).click();
  await expect(dialog.getByRole("alert")).toContainText("Nincs elég szabad készlet");

  await dialog.getByLabel("Mennyiség").fill("1");
  await dialog.getByRole("button", { name: "Áthelyezés rögzítése" }).click();
  await expect(toast(page)).toContainText("Áthelyezés rögzítve");

  await page.goto("/stock-movements");
  await expect(page.getByRole("row", { name: /NET-013.*Áthelyezés: BUD → DEB/ }).first()).toBeVisible();
});
