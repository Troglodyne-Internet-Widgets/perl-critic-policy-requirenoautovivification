package Perl::Critic::Autovivification;

# ABSTRACT: Where in a document a no autovivification turns each category on.

use strict;
use warnings FATAL => 'all';

use 5.014;

use re '/aa';

use Exporter qw{ import };
use Readonly;
use Scalar::Util qw{ refaddr };

our @EXPORT_OK = qw{ pragmas_in is_covered ancestor_addresses };

=head1 Perl::Critic::Autovivification

=head2 SYNOPSIS

    use Perl::Critic::Autovivification qw{ pragmas_in is_covered };

    my @pragmas = pragmas_in( $doc, \%equivalent_modules );
    my $covered = is_covered( $elem, 'delete', \@pragmas );

=head2 DESCRIPTION

The policies of this distribution share these functions.  They read the
C<use autovivification> and C<no autovivification> statements of a
L<PPI::Document>, and say which categories of the pragma are on at an element.
"SCOPE AND CATEGORIES" in
L<Perl::Critic::Policy::Variables::RequireNoAutovivification> gives the rules.

=head2 FUNCTIONS

=head3 pragmas_in

    my @pragmas = pragmas_in( $doc, \%equivalent_modules );

The statements of C<$doc> that turn categories on or off, in the order of the
document.  Each is a hash: C<statement>, the L<PPI::Statement::Include>; C<on>,
true for C<no autovivification>; and C<categories>, an array of names.  A
C<use> of a module that is a key of C<%equivalent_modules> counts as
C<no autovivification;>.  A statement that names no category is left out.

Returns a list of HashRef, which is empty when C<$doc> has no such statement.

=cut

Readonly::Scalar my $PRAGMA => 'autovivification';

# What "no autovivification" turns on without arguments, and every category
# that "use autovivification" can take away.
Readonly::Array my @DEFAULT_CATEGORIES => qw{ fetch exists delete };
Readonly::Hash my %CATEGORY => map { $_ => 1 } @DEFAULT_CATEGORIES, 'store';

Readonly::Hash my %COMMA => map { $_ => 1 } ( q{,}, '=>' );

sub pragmas_in {
    my ( $doc, $equivalent ) = @_;

    my $includes = $doc->find('PPI::Statement::Include') or return;

    my @pragmas;
    foreach my $include (@$includes) {
        my $module = $include->module;
        my $type   = $include->type;
        if ( $type eq 'use' && $equivalent->{$module} ) {
            push @pragmas, { statement => $include, on => 1, categories => [@DEFAULT_CATEGORIES] };
            next;
        }
        next unless $module eq $PRAGMA && ( $type eq 'use' || $type eq 'no' );

        my $on         = $type eq 'no';
        my @words      = _argument_words($include);
        my @categories = !@words ? () : !defined $words[0] ? ( $on ? @DEFAULT_CATEGORIES : keys %CATEGORY ) : grep { $CATEGORY{$_} } @words;
        push @pragmas, { statement => $include, on => $on, categories => \@categories } if @categories;
    }
    return @pragmas;
}

# The words of the arguments of $include.  A lone undef when there are no
# arguments, or arguments that cannot be read without running them, both of
# which mean the defaults.  An empty list when the arguments are an empty list,
# since then perl does not call unimport or import at all.
sub _argument_words {
    my ($include) = @_;

    my @arguments = $include->arguments;
    return (undef) unless @arguments;

    my @flat;
    foreach my $argument (@arguments) {
        push @flat, _flatten($argument);
    }

    my @words;
    foreach my $argument (@flat) {
        if ( $argument->isa('PPI::Token::QuoteLike::Words') ) {
            push @words, $argument->literal;
        }
        elsif ( $argument->isa('PPI::Token::Quote') ) {
            return (undef) if $argument->can('interpolations') && $argument->interpolations;
            push @words, $argument->string;
        }
        elsif ( $argument->isa('PPI::Token::Word') ) {
            push @words, $argument->content;
        }
        elsif ( !( $argument->isa('PPI::Token::Operator') && $COMMA{ $argument->content } ) ) {
            return (undef);
        }
    }
    return @words;
}

# $elem, or the significant tokens inside it when it is a list.
sub _flatten {
    my ($elem) = @_;

    my @todo = ($elem);
    my @flat;
    while ( my $next = shift @todo ) {
        if ( !$next->isa('PPI::Structure::List') ) {
            push @flat, $next;
            next;
        }
        my @inside;
        foreach my $statement ( $next->schildren ) {
            push @inside, $statement->schildren;
        }
        unshift @todo, @inside;
    }
    return @flat;
}

=head3 is_covered

    my $covered = is_covered( $elem, 'delete', \@pragmas );

Whether the pragmas from L</pragmas_in> that are in scope at C<$elem> turn
on the category.

Returns Bool: true when the category is on at C<$elem>.

=cut

sub is_covered {
    my ( $elem, $category, $pragmas ) = @_;

    my %on;
    foreach my $pragma (@$pragmas) {
        next if !_is_in_scope( $pragma->{statement}, $elem );
        foreach my $name ( @{ $pragma->{categories} } ) {
            if ( $pragma->{on} ) { $on{$name} = 1 }
            else                 { delete $on{$name} }
        }
    }
    return $on{$category};
}

# Whether $statement is in a block around $elem, and before it.  The lexical
# scope of a pragma is the rest of the block that it is in.
sub _is_in_scope {
    my ( $statement, $elem ) = @_;

    my $scope    = refaddr( $statement->parent );
    my %ancestor = map { $_ => 1 } ancestor_addresses($elem);
    return unless $ancestor{$scope};

    my ( $statement_line, $statement_column ) = @{ $statement->location }[ 0, 1 ];
    my ( $line,           $column )           = @{ $elem->location }[ 0, 1 ];
    return $statement_line < $line || ( $statement_line == $line && $statement_column < $column );
}

=head3 ancestor_addresses

    my %ancestor = map { $_ => 1 } ancestor_addresses($elem);

The C<refaddr> of each parent of C<$elem>, nearest first, up to the document.

Returns a list of Int, which is empty for the document itself.

=cut

sub ancestor_addresses {
    my ($elem) = @_;

    my @ancestors;
    for ( my $parent = $elem->parent; $parent; $parent = $parent->parent ) {
        push @ancestors, refaddr($parent);
    }
    return @ancestors;
}

1;
