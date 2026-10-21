"""In-memory реализация доменного интерфейса CasenestClient для тестов движка.

Одинаковое поведение: те же методы, детерминированные id, журнал мутаций
``calls`` — чтобы проверять, что повторный прогон не делает ни одной записи.
"""
from __future__ import annotations

PROFILES = {
    "sync-bot@casenest.local": {"id": "bot-1", "email": "sync-bot@casenest.local"},
    "admin@casenest.local": {"id": "admin-1", "email": "admin@casenest.local"},
}


class FakeClient:
    def __init__(self, *, clients=None, projects=None, modules=None, artifacts=None):
        self.clients = clients or []
        self.projects = projects or []
        self.modules = modules or []
        self.artifacts = artifacts or []
        self.steps: list[dict] = []
        self.items: list[dict] = []
        self.members: list[dict] = []
        self.calls: list[tuple] = []

    # -- справочники --------------------------------------------------------

    def find_clients(self, name):
        return [dict(c) for c in self.clients if c["name"] == name]

    def create_client(self, name):
        row = {"id": f"client-{len(self.clients) + 1}", "name": name}
        self.clients.append(row)
        self.calls.append(("create_client", name))
        return dict(row)

    def profile_by_email(self, email):
        profile = PROFILES.get(email)
        return dict(profile) if profile else None

    def add_client_member(self, client_id, user_id, role):
        self.members.append({"client_id": client_id, "user_id": user_id, "role": role})
        self.calls.append(("add_client_member", client_id, user_id, role))

    def find_projects(self, client_id, name):
        return [dict(p) for p in self.projects
                if p["client_id"] == client_id and p["name"] == name]

    def create_project(self, client_id, name):
        row = {"id": f"project-{len(self.projects) + 1}",
               "client_id": client_id, "name": name}
        self.projects.append(row)
        self.calls.append(("create_project", name))
        return dict(row)

    # -- структура ----------------------------------------------------------

    def list_modules(self, project_id):
        return [dict(m) for m in self.modules if m["project_id"] == project_id]

    def create_module(self, project_id, parent_id, name, position):
        row = {"id": f"module-{len(self.modules) + 1}", "project_id": project_id,
               "parent_module_id": parent_id, "name": name, "position": position}
        self.modules.append(row)
        self.calls.append(("create_module", name))
        return dict(row)

    # -- контент ------------------------------------------------------------

    def list_artifacts(self, module_ids):
        return [dict(a) for a in self.artifacts if a["module_id"] in module_ids]

    def list_steps(self, artifact_ids):
        return [dict(s) for s in self.steps if s["artifact_id"] in artifact_ids]

    def list_checklist_items(self, artifact_ids):
        return [dict(i) for i in self.items if i["artifact_id"] in artifact_ids]

    def create_artifact(self, payload):
        row = dict(payload)
        row["id"] = f"artifact-{len(self.artifacts) + 1}"
        self.artifacts.append(row)
        self.calls.append(("create_artifact", payload["title"]))
        return dict(row)

    def update_artifact(self, artifact_id, patch):
        for row in self.artifacts:
            if row["id"] == artifact_id:
                row.update(patch)
        self.calls.append(("update_artifact", artifact_id, sorted(patch)))

    def create_steps(self, rows):
        self.steps.extend(dict(r) for r in rows)
        self.calls.append(("create_steps", len(rows)))

    def create_checklist_items(self, rows):
        self.items.extend(dict(r) for r in rows)
        self.calls.append(("create_checklist_items", len(rows)))

    def delete_steps(self, artifact_id):
        self.steps = [s for s in self.steps if s["artifact_id"] != artifact_id]
        self.calls.append(("delete_steps", artifact_id))

    def delete_checklist_items(self, artifact_id):
        self.items = [i for i in self.items if i["artifact_id"] != artifact_id]
        self.calls.append(("delete_checklist_items", artifact_id))
