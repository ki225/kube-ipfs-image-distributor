#!/usr/bin/env python3
import json
from typing import Any, Dict, List, Optional

import psycopg
from psycopg.rows import dict_row


class RegistryStore:
    def __init__(self, database_url: str) -> None:
        self.database_url = database_url
        self.ensure_schema()

    def _connect(self):
        return psycopg.connect(self.database_url, row_factory=dict_row)

    def ensure_schema(self) -> None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    CREATE TABLE IF NOT EXISTS registry_layers (
                        digest TEXT PRIMARY KEY,
                        cid TEXT NOT NULL
                    )
                    """
                )
                cur.execute(
                    """
                    CREATE TABLE IF NOT EXISTS registry_images (
                        image_name TEXT PRIMARY KEY,
                        manifest_cid TEXT NOT NULL,
                        config_cid TEXT,
                        layer_count INTEGER,
                        source_type TEXT,
                        source_details JSONB NOT NULL DEFAULT '{}'::jsonb,
                        updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
                    )
                    """
                )
            conn.commit()

    def ping(self) -> None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
                cur.fetchone()

    def list_images(self) -> Dict[str, Any]:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT image_name, manifest_cid, config_cid, layer_count, source_type, updated_at
                    FROM registry_images
                    ORDER BY image_name
                    """
                )
                rows = cur.fetchall()
        return {
            "items": [
                {
                    "image": row["image_name"],
                    "manifest_cid": row["manifest_cid"],
                    "config_cid": row["config_cid"],
                    "layer_count": row["layer_count"],
                    "source_type": row["source_type"],
                    "updated_at": row["updated_at"].isoformat() if row["updated_at"] else None,
                }
                for row in rows
            ]
        }

    def get_image(self, image_name: str) -> Optional[Dict[str, Any]]:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT image_name, manifest_cid, config_cid, layer_count, source_type, updated_at
                    FROM registry_images
                    WHERE image_name = %s
                    """,
                    (image_name,),
                )
                row = cur.fetchone()
        if not row:
            return None
        return {
            "image": row["image_name"],
            "manifest_cid": row["manifest_cid"],
            "config_cid": row["config_cid"],
            "layer_count": row["layer_count"],
            "source_type": row["source_type"],
            "updated_at": row["updated_at"].isoformat() if row["updated_at"] else None,
        }

    def get_layer_mapping(self, digest: str) -> Dict[str, Any]:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT cid FROM registry_layers WHERE digest = %s",
                    (digest,),
                )
                row = cur.fetchone()
        cid = row["cid"] if row else None
        return {"digest": digest, "cid": cid, "exists": cid is not None}

    def save_image(
        self,
        image_name: str,
        manifest_cid: str,
        config_cid: str,
        layer_results: List[Dict[str, str]],
        source_type: str,
        source_details: Dict[str, Any],
        updated_at: str,
    ) -> None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                for item in layer_results:
                    cur.execute(
                        """
                        INSERT INTO registry_layers (digest, cid)
                        VALUES (%s, %s)
                        ON CONFLICT (digest) DO UPDATE SET cid = EXCLUDED.cid
                        """,
                        (item["digest"], item["cid"]),
                    )
                cur.execute(
                    """
                    INSERT INTO registry_images (
                        image_name, manifest_cid, config_cid, layer_count,
                        source_type, source_details, updated_at
                    )
                    VALUES (%s, %s, %s, %s, %s, %s::jsonb, %s)
                    ON CONFLICT (image_name) DO UPDATE SET
                        manifest_cid = EXCLUDED.manifest_cid,
                        config_cid = EXCLUDED.config_cid,
                        layer_count = EXCLUDED.layer_count,
                        source_type = EXCLUDED.source_type,
                        source_details = EXCLUDED.source_details,
                        updated_at = EXCLUDED.updated_at
                    """,
                    (
                        image_name,
                        manifest_cid,
                        config_cid,
                        len(layer_results),
                        source_type,
                        json.dumps(source_details),
                        updated_at,
                    ),
                )
            conn.commit()
