<?php

namespace App\Support;
use Laravel\Scout\Builder as ScoutBuilder;
use Illuminate\Contracts\Database\Query\Builder;
use Jenssegers\Mongodb\Eloquent\Builder as MongoDbBuilder;

class RepositoryQueryBase
{
    public function __construct(
        private readonly \Closure $getQueryable,
        private readonly \Closure $getSearchable)
    {
    }

    /**
     * Repositories outlive a request under RoadRunner, so a cached builder would leak
     * filters, ordering and scopes from one request into the next. Always build fresh.
     *
     * @param bool $createNew Kept for existing callers; every call returns a new builder.
     */
    protected function queryable(bool $createNew = false): Builder|MongoDbBuilder
    {
        $callback = $this->getQueryable;
        return $callback();
    }

    /**
     * @param bool $createNew Kept for existing callers; every call returns a new builder.
     */
    protected function searchable(string $keywords, ?\Closure $callback = null, bool $createNew = false): ScoutBuilder
    {
        $getSearchable = $this->getSearchable;
        return $getSearchable($keywords, $callback);
    }
}
