#!/usr/bin/env python3
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import threading
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional

import requests
from registry_store import RegistryStore


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


class JobNotFoundError(KeyError):
    pass


class BuilderService:
    def __init__(
        self,
        database_url: str,
        ipfs_api: str,
        jobs_root: str,
        buildkit_host: str,
        publish_ipns: bool = False,
        ipns_key: str = "docker-registry",
    ) -> None:
        self.registry_store = RegistryStore(database_url)
        self.ipfs_api = ipfs_api.rstrip("/")
        self.jobs_root = Path(jobs_root)
        self.buildkit_host = buildkit_host
        self.publish_ipns = publish_ipns
        self.ipns_key = ipns_key
        self._jobs_lock = threading.Lock()
        self._jobs: Dict[str, Dict[str, Any]] = {}
        self.jobs_root.mkdir(parents=True, exist_ok=True)

    def create_job(self, job_type: str, source: Dict[str, Any]) -> Dict[str, Any]:
        job_id = f"job_{job_type}_{uuid.uuid4().hex[:12]}"
        workspace = self.jobs_root / job_id
        workspace.mkdir(parents=True, exist_ok=True)
        job = {
            "job_id": job_id,
            "type": job_type,
            "status": "queued",
            "message": "Job queued",
            "progress": {"stage": "queued", "percentage": 0},
            "source": source,
            "result": None,
            "error": None,
            "logs": [],
            "workspace": str(workspace),
            "started_at": None,
            "finished_at": None,
            "created_at": utc_now(),
        }
        with self._jobs_lock:
            self._jobs[job_id] = job
        self._persist_job(job)
        return self._public_job(job)

    def list_jobs(self) -> List[Dict[str, Any]]:
        with self._jobs_lock:
            return [self._public_job(job) for job in self._jobs.values()]

    def get_job(self, job_id: str) -> Dict[str, Any]:
        with self._jobs_lock:
            job = self._jobs.get(job_id)
        if not job:
            raise JobNotFoundError(job_id)
        return self._public_job(job)

    def get_job_logs(self, job_id: str) -> Dict[str, Any]:
        with self._jobs_lock:
            job = self._jobs.get(job_id)
        if not job:
            raise JobNotFoundError(job_id)
        return {"job_id": job_id, "logs": list(job["logs"])}

    def delete_job(self, job_id: str) -> bool:
        with self._jobs_lock:
            job = self._jobs.pop(job_id, None)
        if not job:
            raise JobNotFoundError(job_id)
        workspace = Path(job["workspace"])
        if workspace.exists():
            shutil.rmtree(workspace, ignore_errors=True)
        return True

    def list_images(self) -> Dict[str, Any]:
        return self.registry_store.list_images()

    def get_image(self, image_name: str) -> Optional[Dict[str, Any]]:
        return self.registry_store.get_image(image_name)

    def get_layer_mapping(self, digest: str) -> Dict[str, Any]:
        return self.registry_store.get_layer_mapping(digest)

    def run_import_async(self, job_id: str, payload: Dict[str, Any]) -> None:
        self._run_async(job_id, self._run_import_job, payload)

    def run_build_async(self, job_id: str, payload: Dict[str, Any]) -> None:
        self._run_async(job_id, self._run_build_job, payload)

    def health(self) -> Dict[str, Any]:
        status = {
            "status": "ok",
            "service": "image-builder",
            "buildkit": self._probe_buildkit(),
            "ipfs": self._probe_ipfs(),
            "registry": self._probe_registry(),
            "timestamp": utc_now(),
        }
        if "error" in (status["buildkit"], status["ipfs"], status["registry"]):
            status["status"] = "degraded"
        return status

    def _run_async(self, job_id: str, func, payload: Dict[str, Any]) -> None:
        thread = threading.Thread(target=self._job_wrapper, args=(job_id, func, payload), daemon=True)
        thread.start()

    def _job_wrapper(self, job_id: str, func, payload: Dict[str, Any]) -> None:
        self._update_job(job_id, status="running", message="Job started", progress={"stage": "starting", "percentage": 5}, started_at=utc_now())
        try:
            result = func(job_id, payload)
            self._update_job(
                job_id,
                status="succeeded",
                message="Job completed",
                progress={"stage": "completed", "percentage": 100},
                result=result,
                finished_at=utc_now(),
            )
        except Exception as exc:  # noqa: BLE001
            self._log(job_id, f"[ERROR] {exc}")
            self._update_job(
                job_id,
                status="failed",
                message=str(exc),
                error={"message": str(exc)},
                progress={"stage": "failed", "percentage": 100},
                finished_at=utc_now(),
            )

    def _run_import_job(self, job_id: str, payload: Dict[str, Any]) -> Dict[str, Any]:
        workspace = Path(self._require_job(job_id)["workspace"])
        archive_path = workspace / "imported-image.tar"
        source_image = payload["source_image"]
        target_image = payload["target_image"]
        insecure = bool(payload.get("insecure", False))
        self._log(job_id, f"[INFO] Importing remote image {source_image} as {target_image}")
        self._update_job(job_id, progress={"stage": "importing_remote_image", "percentage": 15})

        cmd = [
            "skopeo",
            "copy",
            "--insecure-policy",
        ]
        if insecure:
            cmd.extend(["--src-tls-verify=false", "--dest-tls-verify=false"])
        cmd.extend(
            [
                f"docker://{source_image}",
                f"docker-archive:{archive_path}:{target_image}",
            ]
        )
        self._run_command(job_id, cmd)
        self._update_job(job_id, progress={"stage": "processing_layers", "percentage": 50})
        return self._ingest_docker_archive(job_id, archive_path, target_image, "import", {"source_image": source_image})

    def _run_build_job(self, job_id: str, payload: Dict[str, Any]) -> Dict[str, Any]:
        workspace = Path(self._require_job(job_id)["workspace"])
        context_dir = workspace / "context"
        dockerfile_dir = workspace / "dockerfile"
        dockerfile_dir.mkdir(parents=True, exist_ok=True)
        context_dir.mkdir(parents=True, exist_ok=True)
        target_image = payload["target_image"]
        dockerfile_name = payload.get("dockerfile_name", "Dockerfile")

        if payload.get("context_type") == "git":
            self._log(job_id, f"[INFO] Cloning build context from {payload['context_url']}")
            self._update_job(job_id, progress={"stage": "cloning_context", "percentage": 10})
            clone_cmd = ["git", "clone", "--depth", "1"]
            if payload.get("context_ref"):
                clone_cmd.extend(["--branch", payload["context_ref"]])
            clone_cmd.extend([payload["context_url"], str(context_dir)])
            self._run_command(job_id, clone_cmd)
        else:
            source_context = Path(payload["context_path"])
            if payload.get("context_archive", False):
                self._log(job_id, "[INFO] Extracting uploaded build context")
                self._extract_archive(source_context, context_dir)
            else:
                shutil.copytree(source_context, context_dir, dirs_exist_ok=True)

        dockerfile_source = Path(payload["dockerfile_path"])
        shutil.copy2(dockerfile_source, dockerfile_dir / dockerfile_name)

        output_tar = workspace / "built-image.tar"
        self._log(job_id, f"[INFO] Building image {target_image} via BuildKit")
        self._update_job(job_id, progress={"stage": "building_image", "percentage": 35})
        cmd = [
            "buildctl",
            "--addr",
            self.buildkit_host,
            "build",
            "--progress=plain",
            "--frontend",
            "dockerfile.v0",
            "--local",
            f"context={context_dir}",
            "--local",
            f"dockerfile={dockerfile_dir}",
            "--opt",
            f"filename={dockerfile_name}",
        ]
        for key, value in sorted(payload.get("build_args", {}).items()):
            cmd.extend(["--opt", f"build-arg:{key}={value}"])
        cmd.extend(["--output", f"type=docker,name={target_image},dest={output_tar}"])
        self._run_command(job_id, cmd)
        self._update_job(job_id, progress={"stage": "processing_layers", "percentage": 65})
        return self._ingest_docker_archive(job_id, output_tar, target_image, "build", {"build_args": payload.get("build_args", {})})

    def _ingest_docker_archive(
        self,
        job_id: str,
        archive_path: Path,
        image_name: str,
        source_type: str,
        source_details: Dict[str, Any],
    ) -> Dict[str, Any]:
        if not archive_path.exists():
            raise RuntimeError(f"Expected archive not found: {archive_path}")

        work_dir = Path(self._require_job(job_id)["workspace"]) / "extracted"
        work_dir.mkdir(parents=True, exist_ok=True)
        self._extract_archive(archive_path, work_dir)

        manifest_path = work_dir / "manifest.json"
        if not manifest_path.exists():
            raise RuntimeError("manifest.json not found in docker archive")

        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        if not manifest:
            raise RuntimeError("manifest.json is empty")
        manifest_entry = manifest[0]

        layer_results: List[Dict[str, str]] = []
        self._log(job_id, "[INFO] Scanning layers for digest/CID mapping")
        for layer_name in manifest_entry.get("Layers", []):
            layer_path = work_dir / layer_name
            digest = self._sha256_digest(layer_path)
            mapping = self.registry_store.get_layer_mapping(digest)
            cid = mapping["cid"]
            if cid:
                self._log(job_id, f"[OK] Reusing existing CID for {digest}")
            else:
                self._log(job_id, f"[INFO] Uploading layer {digest} to IPFS")
                cid = self._upload_to_ipfs(layer_path)
            layer_results.append({"digest": digest, "cid": cid})

        config_rel = manifest_entry["Config"]
        config_path = work_dir / config_rel
        self._log(job_id, "[INFO] Uploading image config to IPFS")
        config_cid = self._upload_to_ipfs(config_path)

        image_manifest = {
            "schemaVersion": 2,
            "config": config_cid,
            "layers": [{"Hash": item["cid"], "Digest": item["digest"]} for item in layer_results],
        }
        image_manifest_path = work_dir / "image-manifest.json"
        image_manifest_path.write_text(json.dumps(image_manifest, indent=2), encoding="utf-8")

        self._log(job_id, "[INFO] Uploading image manifest to IPFS")
        manifest_cid = self._upload_to_ipfs(image_manifest_path)

        self.registry_store.save_image(
            image_name=image_name,
            manifest_cid=manifest_cid,
            config_cid=config_cid,
            layer_results=layer_results,
            source_type=source_type,
            source_details=source_details,
            updated_at=utc_now(),
        )

        if self.publish_ipns:
            self._publish_ipns(job_id, manifest_cid)

        return {
            "manifest_cid": manifest_cid,
            "config_cid": config_cid,
            "layers": layer_results,
            "image": image_name,
            "source_type": source_type,
        }

    def _upload_to_ipfs(self, file_path: Path) -> str:
        with file_path.open("rb") as fh:
            resp = requests.post(
                f"{self.ipfs_api}/api/v0/add",
                params={"quiet": "true"},
                files={"file": (file_path.name, fh)},
                timeout=60,
            )
        resp.raise_for_status()
        lines = [line for line in resp.text.splitlines() if line.strip()]
        payload = json.loads(lines[-1]) if lines else {}
        cid = payload.get("Hash")
        if not cid:
            raise RuntimeError(f"IPFS upload returned no CID for {file_path}")
        return cid

    def _publish_ipns(self, job_id: str, manifest_cid: str) -> None:
        self._log(job_id, f"[INFO] Publishing manifest {manifest_cid} to IPNS")
        requests.post(
            f"{self.ipfs_api}/api/v0/name/publish",
            params={"arg": manifest_cid, "key": self.ipns_key},
            timeout=30,
        ).raise_for_status()

    def _probe_buildkit(self) -> str:
        try:
            subprocess.run(
                ["buildctl", "--addr", self.buildkit_host, "debug", "workers"],
                check=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                timeout=10,
            )
            return "ok"
        except Exception:  # noqa: BLE001
            return "error"

    def _probe_ipfs(self) -> str:
        try:
            resp = requests.post(f"{self.ipfs_api}/api/v0/version", timeout=10)
            resp.raise_for_status()
            return "ok"
        except Exception:  # noqa: BLE001
            return "error"

    def _probe_registry(self) -> str:
        try:
            self.registry_store.ping()
            return "ok"
        except Exception:  # noqa: BLE001
            return "error"

    def _extract_archive(self, archive_path: Path, destination: Path) -> None:
        destination.mkdir(parents=True, exist_ok=True)
        shutil.unpack_archive(str(archive_path), str(destination))

    def _sha256_digest(self, file_path: Path) -> str:
        sha = hashlib.sha256()
        with file_path.open("rb") as fh:
            for chunk in iter(lambda: fh.read(1024 * 1024), b""):
                sha.update(chunk)
        return f"sha256:{sha.hexdigest()}"

    def _run_command(self, job_id: str, cmd: List[str], cwd: Optional[Path] = None) -> None:
        self._log(job_id, f"[CMD] {' '.join(cmd)}")
        process = subprocess.Popen(
            cmd,
            cwd=str(cwd) if cwd else None,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        assert process.stdout is not None
        for line in process.stdout:
            self._log(job_id, line.rstrip())
        ret = process.wait()
        if ret != 0:
            raise RuntimeError(f"Command failed with exit code {ret}: {' '.join(cmd)}")

    def _log(self, job_id: str, message: str) -> None:
        with self._jobs_lock:
            job = self._jobs.get(job_id)
            if not job:
                raise JobNotFoundError(job_id)
            job["logs"].append(message)
            self._persist_job(job)

    def _update_job(self, job_id: str, **changes: Any) -> None:
        with self._jobs_lock:
            job = self._jobs.get(job_id)
            if not job:
                raise JobNotFoundError(job_id)
            job.update(changes)
            self._persist_job(job)

    def _require_job(self, job_id: str) -> Dict[str, Any]:
        with self._jobs_lock:
            job = self._jobs.get(job_id)
        if not job:
            raise JobNotFoundError(job_id)
        return job

    def _persist_job(self, job: Dict[str, Any]) -> None:
        workspace = Path(job["workspace"])
        workspace.mkdir(parents=True, exist_ok=True)
        payload = {k: v for k, v in job.items() if k != "workspace"}
        payload["workspace"] = str(workspace)
        with (workspace / "job.json").open("w", encoding="utf-8") as fh:
            json.dump(payload, fh, indent=2)

    def _public_job(self, job: Dict[str, Any]) -> Dict[str, Any]:
        return {
            "job_id": job["job_id"],
            "type": job["type"],
            "status": job["status"],
            "message": job["message"],
            "progress": job["progress"],
            "source": job["source"],
            "result": job["result"],
            "error": job["error"],
            "started_at": job["started_at"],
            "finished_at": job["finished_at"],
            "created_at": job["created_at"],
        }
