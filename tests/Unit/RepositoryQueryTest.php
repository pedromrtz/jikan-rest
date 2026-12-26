<?php

namespace Tests\Unit;

use App\Support\RepositoryQuery;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Collection;
use PHPUnit\Framework\TestCase;

class RepositoryQueryTest extends TestCase
{
    public function test_filtered_queries_do_not_reuse_mutable_builders(): void
    {
        $repository = new RepositoryQuery(
            fn () => new RecordingQueryBuilder(),
            fn () => null
        );

        $first = $repository->filter(new Collection(['order_by' => 'score', 'genres' => '2,10']));
        $second = $repository->filter(new Collection(['order_by' => 'popularity', 'genres_exclude' => '26,28']));

        $this->assertNotSame($first, $second);
        $this->assertSame([['order_by' => 'score', 'genres' => '2,10']], $first->filters);
        $this->assertSame([['order_by' => 'popularity', 'genres_exclude' => '26,28']], $second->filters);
    }
}

class RecordingQueryBuilder extends Builder
{
    public array $filters = [];

    public function __construct()
    {
    }

    public function filter(Collection $params): self
    {
        $this->filters[] = $params->all();
        return $this;
    }
}
