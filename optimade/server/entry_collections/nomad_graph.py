from typing import Any, Optional

import requests
from lark import Transformer

from optimade.models import EntryResource
from optimade.server.config import ServerConfig
from optimade.server.entry_collections import EntryCollection, PaginationMechanism
from optimade.server.logger import get_logger
from optimade.server.mappers import BaseResourceMapper
from optimade.server.query_params import EntryListingQueryParams, SingleEntryQueryParams


class NomadGraphCollection(EntryCollection):
    """Queries NOMAD's own Graph API (`POST {nomad_base_url}/graph/query`) instead of
    a private Elasticsearch index.

    NOMAD's search query model already accepts a raw OPTIMADE filter string as a
    first-class criterion (`optimade_filter`, see `nomad.search._api_to_es_query`,
    backed by NOMAD's own `nomad.app.optimade.filterparser`). This means the OPTIMADE
    filter string can be forwarded to NOMAD as-is and parsed/validated server-side,
    so no local filter-AST-to-query transformer is needed here, unlike the Mongo and
    (former) Elasticsearch backends.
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
            # Unused: filters are forwarded to NOMAD as a raw string rather than
            # compiled locally, see `handle_query_params` below.
            transformer=Transformer(),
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

    def handle_query_params(
        self, params: EntryListingQueryParams | SingleEntryQueryParams
    ) -> dict[str, Any]:
        """As the base implementation, but the parsed/compiled `filter` AST is
        replaced with the original filter string: NOMAD parses and validates
        OPTIMADE filters itself via its `optimade_filter` query criterion.
        """
        criteria = super().handle_query_params(params)
        criteria["filter"] = getattr(params, "filter", None)
        return criteria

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
        query: dict[str, Any] = {}
        if criteria.get("filter"):
            query["optimade_filter"] = criteria["filter"]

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
