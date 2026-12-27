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

    public function test_where_queries_do_not_reuse_mutable_builders(): void
    {
        $repository = new RepositoryQuery(
            fn () => new RecordingQueryBuilder(),
            fn () => null
        );

        $first = $repository->where('airing', true);
        $second = $repository->where('status', 'Not yet aired');

        $this->assertNotSame($first, $second);
        $this->assertSame([['airing', true]], $first->wheres);
        $this->assertSame([['status', 'Not yet aired']], $second->wheres);
    }

    public function test_repository_hands_out_a_fresh_builder_on_every_call(): void
    {
        $repository = new class(fn () => new RecordingQueryBuilder(), fn () => null) extends RepositoryQuery {
            public function builders(): array
            {
                return [$this->queryable(), $this->queryable(true), $this->queryable()];
            }
        };

        [$first, $second, $third] = $repository->builders();

        $this->assertNotSame($first, $second);
        $this->assertNotSame($first, $third);
        $this->assertNotSame($second, $third);
    }
}

class RecordingQueryBuilder extends Builder
{
    public array $filters = [];
    public array $wheres = [];

    public function __construct()
    {
    }

    public function filter(Collection $params): self
    {
        $this->filters[] = $params->all();
        return $this;
    }

    public function where($column, $operator = null, $value = null, $boolean = 'and')
    {
        $this->wheres[] = [$column, $operator];
        return $this;
    }
}
