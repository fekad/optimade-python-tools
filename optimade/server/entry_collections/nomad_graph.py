from typing import Any, Optional

import requests

from optimade.filtertransformers.nomad_graph import NomadGraphTransformer
from optimade.models import EntryResource
from optimade.server.config import ServerConfig
from optimade.server.entry_collections import EntryCollection, PaginationMechanism
from optimade.server.logger import get_logger
from optimade.server.mappers import BaseResourceMapper


class NomadGraphCollection(EntryCollection):
    """Queries NOMAD's own Graph API (`POST {nomad_base_url}/graph/query`) instead of
    a private Elasticsearch index.

    OPTIMADE filters are compiled locally into NOMAD's own native search criteria
    dict by `NomadGraphTransformer`, targeting `results.material` (NOMAD's regular,
    actively-maintained materials data) rather than NOMAD's `optimade_filter` query
    criterion, which queries the `OptimadeEntry` section slated for deprecation.
    """

    pagination_mechanism = PaginationMechanism("page_offset")

    def __init__(
        self,
        name: str,
        resource_cls: type[EntryResource],
        resource_mapper: BaseResourceMapper,
        config: ServerConfig,
        session: Optional["requests.Session"] = None,
    ):
        super().__init__(
            resource_cls=resource_cls,
            resource_mapper=resource_mapper,
            transformer=NomadGraphTransformer(mapper=resource_mapper),
            config=config,
        )

        self.config = config
        self.name = name

        self.session = session or requests.Session()
        if config.nomad_api_token:
            self.session.headers["Authorization"] = f"Bearer {config.nomad_api_token}"

        get_logger().info(
            "Using: NOMAD Graph API backend at %s", config.nomad_base_url
        )

    def count(self, *args: Any, **kwargs: Any) -> int:
        raise NotImplementedError

    def __len__(self) -> int:
        response = self._graph_search(
            {
                "owner": "public",
                "query": {},
                "pagination": {"page_size": 1},
                "required": {"include": ["entry_id"]},
            }
        )
        return response.get("pagination", {}).get("total", 0)

    def insert(self, data: list[EntryResource | dict]) -> None:
        raise NotImplementedError(
            "NomadGraphCollection is a read-only translation of NOMAD's own API "
            "and cannot insert data."
        )

    def _graph_search(self, metadata_query: dict[str, Any]) -> dict[str, Any]:
        """POSTs a `search`-rooted request to NOMAD's Graph API and returns the
        `search` node of the response: a dict mapping matched `entry_id`s to their
        (metadata-only) documents, plus a sibling `pagination` key.
        """
        response = self.session.post(
            f"{self.config.nomad_base_url}/graph/query",
            json={
                "search": {
                    "m_request": {"query": metadata_query, "directive": "plain"}
                }
            },
            timeout=30,
        )
        response.raise_for_status()
        return response.json()["search"]

    def _run_db_query(
        self, criteria: dict[str, Any], single_entry: bool = False
    ) -> tuple[list[dict[str, Any]], int | None, bool]:
        # `criteria["filter"]` is already a NOMAD-native query dict, compiled by
        # `NomadGraphTransformer` (or `{}` if no filter was given).
        query: dict[str, Any] = criteria.get("filter") or {}

        limit = criteria.get("limit", self.config.page_limit)
        page_offset = criteria.get("skip", 0) or 0
        pagination: dict[str, Any] = {"page_size": limit, "page_offset": page_offset}

        sort = list(criteria.get("sort") or [])
        if sort:
            field, sort_dir = sort[0]
            pagination["order_by"] = field
            pagination["order"] = "desc" if sort_dir == -1 else "asc"

        # As with the Mongo/Elasticsearch backends: fetch all fields known to the
        # mapper and let `EntryCollection.find()` trim to the requested subset.
        all_aliased_fields = sorted(
            {
                self.resource_mapper.get_backend_field(field)
                for field in self.all_fields
            }
        )

        response = self._graph_search(
            {
                "owner": "public",
                "query": query,
                "pagination": pagination,
                "required": {"include": all_aliased_fields},
            }
        )

        pagination_response = response.pop("pagination", {})
        results = list(response.values())

        data_returned = pagination_response.get("total")
        if data_returned is None:
            data_returned = len(results)

        if single_entry:
            more_data_available = False
        else:
            more_data_available = page_offset + limit < data_returned

        return results, data_returned, more_data_available
