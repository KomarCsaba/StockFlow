import { Logo } from "./logo";
import { SidebarNav } from "./sidebar-nav";

export function AppSidebar() {
  return (
    <aside className="hidden w-64 shrink-0 flex-col border-r border-sidebar-border bg-sidebar lg:flex">
      <div className="flex h-16 items-center px-5">
        <Logo />
      </div>
      <div className="flex-1 overflow-y-auto px-3 py-2">
        <SidebarNav />
      </div>
      <div className="border-t border-sidebar-border px-5 py-4 text-xs text-muted-foreground">
        Perl + PostgreSQL backend
      </div>
    </aside>
  );
}
